from __future__ import annotations

import os
import time
from collections.abc import Callable
from typing import TypedDict

from tacito import files, legacy, live_store, storage
from tacito.json_types import JsonObject
from tacito.plugins import events, host, manifest, runner

EVENT = manifest.Event.LIVE_SEGMENTS
BUDGET_S = 45.0
MAX_FAILURES = 3
MAX_STORED_CARDS = 200
MAX_SEEN_MATCHES = 1000


def _segment(t: JsonObject) -> JsonObject:
    return {"speaker": t["speaker"], "start": t["start"], "end": t["end"], "text": t["text"]}


def _segment_key(segment: JsonObject) -> str:
    return f"{segment['start']}|{segment['speaker']}"


def _hook_id(p: manifest.Plugin, hook: manifest.Hook) -> str:
    return f"{p.name}#{hook.index}"


def _card_key(card: JsonObject) -> tuple[object, object, object]:
    return card.get("plugin"), card.get("event"), card.get("id")


def read_cards(folder: str) -> list[JsonObject]:
    cards = legacy.upgrade("live_cards", storage.read_json(live_store.live_file(folder, "cards.json"), []))
    return [card for card in cards if isinstance(card, dict)] if isinstance(cards, list) else []


def store_cards(folder: str, cards: list[JsonObject]) -> list[JsonObject]:
    dv = live_store.live_dir(folder)
    with files.file_lock(os.path.join(dv, ".cards.lock")):
        merged = {_card_key(card): card for card in [*read_cards(folder), *cards]}
        ordered = sorted(merged.values(), key=lambda card: (card.get("at_s") is None, card.get("at_s") or 0.0))
        kept = ordered[-MAX_STORED_CARDS:]
        files.write_json_atomic(live_store.live_file(folder, "cards.json"), kept)
    return kept


class _State(TypedDict):
    dispatched: list[str]
    seen: dict[str, list[str]]
    failures: dict[str, int]
    deferred: dict[str, list[str]]


def _dict_field(raw: JsonObject, key: str) -> JsonObject:
    value = raw.get(key)
    return value if isinstance(value, dict) else {}


def _read_state(folder: str) -> _State:
    raw = storage.read_json(live_store.live_file(folder, "plugins.json"), {})
    raw = raw if isinstance(raw, dict) else {}
    dispatched = raw.get("dispatched")
    return {
        "dispatched": dispatched if isinstance(dispatched, list) else [],
        "seen": _dict_field(raw, "seen"),
        "failures": _dict_field(raw, "failures"),
        "deferred": _dict_field(raw, "deferred"),
    }


class _Dispatch:
    def __init__(self, folder: str, clock: Callable[[], float]) -> None:
        self.folder, self.clock = folder, clock
        self.deadline = clock() + BUDGET_S
        self.state = _read_state(folder)
        self.segments = live_store.read_segments(folder)
        done = set(self.state["dispatched"])
        self.fresh = [_segment_key(t) for t in self.segments if _segment_key(t) not in done]
        self.cards: list[JsonObject] = []

    def batch_for(self, hid: str) -> list[JsonObject]:
        wanted = set(self.state["deferred"].pop(hid, [])) | set(self.fresh)
        return [_segment(t) for t in self.segments if _segment_key(t) in wanted]

    def match_contexts(self, hid: str, hook: manifest.Hook, batch: list[JsonObject]) -> list[JsonObject]:
        seen = self.state["seen"].get(hid, [])
        contexts = [card for card in host.match_contexts(hook, batch) if card["match"] not in seen]
        self.defer(hid, [card["segment"] for card in contexts[host.MAX_CALLS_PER_HOOK :]])
        return contexts[: host.MAX_CALLS_PER_HOOK]

    def mark_seen(self, hid: str, matches: list[str]) -> None:
        if matches:
            self.state["seen"][hid] = [*self.state["seen"].get(hid, []), *matches][-MAX_SEEN_MATCHES:]

    def defer(self, hid: str, segments: list[JsonObject]) -> None:
        if segments:
            waiting = {*self.state["deferred"].get(hid, []), *map(_segment_key, segments)}
            self.state["deferred"][hid] = sorted(waiting)

    def unanswered(
        self, hid: str, *, batch: list[JsonObject], contexts: list[JsonObject] | None, outcomes: list[host.HookOutcome]
    ) -> list[JsonObject]:
        if contexts is None or len(outcomes) < len(contexts):
            return [] if all(o.ok for o in outcomes) else batch
        calls = list(zip(contexts, outcomes, strict=True))
        self.mark_seen(hid, [context["match"] for context, o in calls if o.ok])
        return [context["segment"] for context, o in calls if not o.answered]

    def run(self, p: manifest.Plugin, hook: manifest.Hook) -> None:
        hid = _hook_id(p, hook)
        batch = self.batch_for(hid)
        if not batch or self.state["failures"].get(p.name, 0) >= MAX_FAILURES:
            return
        remaining = self.deadline - self.clock()
        if remaining < runner.timeout_for(EVENT):
            self.defer(hid, batch)
            return
        contexts = self.match_contexts(hid, hook, batch) if hook.match else None
        if contexts == []:
            return
        starts = [card["segment"]["start"] for card in contexts] if contexts else [batch[0]["start"]]
        outcomes = host.run_safely(
            p,
            hook,
            meeting=host.meeting_for(p, self.folder),
            data={"segments": batch},
            extra_contexts=contexts,
            budget=remaining,
        )
        host.record_outcomes(p.name, EVENT, outcomes)
        waiting = self.unanswered(hid, batch=batch, contexts=contexts, outcomes=outcomes)
        self.defer(hid, waiting)
        failed = bool(waiting) and not any(o.ok for o in outcomes)
        self.state["failures"][p.name] = self.state["failures"].get(p.name, 0) + 1 if failed else 0
        for outcome, start in zip(outcomes, starts, strict=False):
            if outcome.ok:
                self.cards += events.clean_cards(
                    outcome.output.get("cards"), plugin=p.name, event=EVENT, default_at_s=start
                )

    def finish(self) -> None:
        self.state["dispatched"] += self.fresh
        files.write_json_atomic(live_store.live_file(self.folder, "plugins.json"), self.state)
        if self.cards:
            store_cards(self.folder, self.cards)


def _dispatch(folder: str, jobs: list[tuple[manifest.Plugin, manifest.Hook]], clock: Callable[[], float]) -> None:
    run = _Dispatch(folder, clock)
    if not run.fresh and not run.state["deferred"]:
        return
    for p, hook in sorted(jobs, key=lambda j: _hook_id(*j) not in run.state["deferred"]):
        run.run(p, hook)
    run.finish()


def live_cards(
    folder: str, *, plugins: list[manifest.Plugin] | None = None, clock: Callable[[], float] = time.monotonic
) -> JsonObject:
    dv = live_store.live_dir(folder)
    jobs = [(p, h) for p in host.selected_plugins(plugins) for h in p.hooks_for(EVENT)]
    if jobs:
        with files.file_lock(os.path.join(dv, ".plugins.lock"), timeout=0) as mine:
            if mine:
                _dispatch(folder, jobs, clock)
    return {"ok": True, "mode": "cards", "cards": read_cards(folder)}
