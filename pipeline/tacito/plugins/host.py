from __future__ import annotations

import re
import sys
from dataclasses import dataclass
from typing import NotRequired, TypedDict, Unpack

from tacito import after, json_line, storage
from tacito.json_types import JsonObject
from tacito.messages import message, shown
from tacito.plugins import command_hook, events, launch, manifest, runner, skip_log, state, templates

MAX_CALLS_PER_HOOK = 20
TASK_FIELDS = ("id", "text", "owner", "due", "at_s")
TURN_FIELDS = ("speaker", "start", "end", "text")


@dataclass
class HookOutcome:
    plugin: str
    hook: int
    ok: bool
    answered: bool
    error: str | None
    output: JsonObject


class HookInputs(TypedDict):
    meeting: JsonObject | None
    data: JsonObject
    extra_contexts: NotRequired[list[JsonObject] | None]
    budget: NotRequired[float | None]


def meeting_for(p: manifest.Plugin, meeting_dir: str | None) -> JsonObject | None:
    if not meeting_dir:
        return None
    try:
        meta = storage.read_meta(meeting_dir)
    except (OSError, ValueError):
        meta = {}
    return events.meeting_block(meeting_dir, meta if isinstance(meta, dict) else {}, scopes=p.scopes, plugin=p.name)


def _transcript(folder: str) -> list[JsonObject]:
    turns = storage.read_doc(folder, "transcript.json", kind="transcript", default=[])
    if not isinstance(turns, list):
        return []
    return [{k: t.get(k) for k in TURN_FIELDS} for t in turns if isinstance(t, dict)]


def envelope_task(t: JsonObject) -> JsonObject:
    return {k: t.get(k) for k in TASK_FIELDS}


def _task(t: JsonObject) -> JsonObject:
    return {**envelope_task(t), "done": bool(t.get("done"))}


def _points(section: JsonObject) -> list[object]:
    return [x.get("text") if isinstance(x, dict) else x for x in section.get("points") or []]


def meeting_data(folder: str) -> JsonObject:
    summary = after.read_summary(folder)
    tasks = [_task(t) for t in summary.get("tasks") or [] if isinstance(t, dict)]
    sections = [
        {"title": s.get("title"), "points": _points(s)} for s in summary.get("sections") or [] if isinstance(s, dict)
    ]
    return {
        "summary": {"sections": sections},
        "tasks": tasks,
        "transcript": _transcript(folder),
        "notes": storage.read_notes(folder)[0],
    }


def match_contexts(hook: manifest.Hook, segments: list[JsonObject]) -> list[JsonObject]:
    seen: set[str] = set()
    contexts: list[JsonObject] = []
    pattern = re.compile(hook.match or "")
    for segment in (s for s in segments if isinstance(s, dict)):
        for found in pattern.finditer(str(segment.get("text", ""))):
            if found.group(0) and found.group(0) not in seen:
                seen.add(found.group(0))
                contexts.append({"match": found.group(0), "segment": segment})
    return contexts


def _mapped(hook: manifest.Hook, result: runner.ToolOutcome) -> runner.ToolOutcome:
    return result if isinstance(result, launch.HookError) else templates.map_result(hook.result, result)


def run_hook(p: manifest.Plugin, hook: manifest.Hook, **inputs: Unpack[HookInputs]) -> list[runner.ToolOutcome]:
    public, secrets = state.resolve_config(p)
    envelope = events.envelope(p, hook.event, meeting=inputs["meeting"], data=inputs["data"], config=public)
    timeout = runner.timeout_for(hook.event)
    budget = inputs.get("budget")
    if hook.kind == manifest.HookKind.COMMAND:
        timeout = timeout if budget is None else min(timeout, budget)
        return [command_hook.run_command(hook, p, envelope, secrets=secrets, timeout=timeout)]
    contexts = (inputs.get("extra_contexts") or [{}])[:MAX_CALLS_PER_HOOK]
    calls = [
        (hook.tool or "", templates.render_object(hook.input, envelope | events.scoped(p, ctx))) for ctx in contexts
    ]
    options = runner.ToolOptions(config=public, secrets=secrets, state_dir=envelope["state_dir"], timeout=timeout)
    results = runner.call_tools(p, p.servers[hook.server or ""], calls, options=options, total=budget)
    return [_mapped(hook, result) for result in results]


def _reason(e: Exception) -> str:
    if isinstance(e, (launch.HookError, manifest.PluginError)):
        return json_line.error_text(shown(e))
    return shown(message("plugin_unexpected", detail=type(e).__name__))


def _outcome(p: manifest.Plugin, hook: manifest.Hook, result: JsonObject | Exception) -> HookOutcome:
    if isinstance(result, Exception):
        answered = isinstance(result, launch.AnswerError)
        return HookOutcome(p.name, hook.index, False, answered, _reason(result), {})
    return HookOutcome(p.name, hook.index, True, True, None, result)


def run_safely(p: manifest.Plugin, hook: manifest.Hook, **inputs: Unpack[HookInputs]) -> list[HookOutcome]:
    try:
        results = run_hook(p, hook, **inputs)
    except Exception as e:
        return [_outcome(p, hook, e)]
    return [_outcome(p, hook, result) for result in results]


def record_outcomes(name: str, event: str, outcomes: list[HookOutcome]) -> None:
    error = next((o.error for o in reversed(outcomes) if not o.ok), None)
    try:
        state.record_result(name, event, error)
    except Exception as e:
        print(f"plugins: could not record the result of {name} ({type(e).__name__})", file=sys.stderr)


def selected_plugins(plugins: list[manifest.Plugin] | None) -> list[manifest.Plugin]:
    try:
        return (
            state.enabled_plugins()
            if plugins is None
            else [p for p in plugins if state.status(p) == state.Status.ENABLED]
        )
    except Exception as e:
        print(f"plugins: could not list plugins ({type(e).__name__})", file=sys.stderr)
        return []


def dispatch(
    event: str, *, meeting_dir: str | None, data: JsonObject, plugins: list[manifest.Plugin] | None = None
) -> list[HookOutcome]:
    outcomes: list[HookOutcome] = []
    for p in selected_plugins(plugins):
        hooks = p.hooks_for(event)
        if not hooks:
            continue
        meeting = meeting_for(p, meeting_dir)
        mine = [o for h in hooks for o in run_safely(p, h, meeting=meeting, data=data)]
        record_outcomes(p.name, event, mine)
        outcomes += mine
    return outcomes


def store_cards(folder: str, cards: list[JsonObject]) -> None:
    from tacito.plugins import live as plugin_live

    if cards:
        plugin_live.store_cards(folder, cards)


def _store_cards(folder: str, outcomes: list[HookOutcome]) -> None:
    for outcome in (o for o in outcomes if o.ok):
        store_cards(
            folder,
            events.clean_cards(
                outcome.output.get("cards"), plugin=outcome.plugin, event=manifest.Event.MEETING_PROCESSED
            ),
        )


def meeting_processed(folder: str, meta: JsonObject) -> None:
    skip_log.awaiting_approval(manifest.Event.MEETING_PROCESSED)
    try:
        outcomes = dispatch(manifest.Event.MEETING_PROCESSED, meeting_dir=folder, data=meeting_data(folder))
        for o in (o for o in outcomes if o.ok):
            skip_log.hook_skipped(o.plugin, o.output)
        _store_cards(folder, outcomes)
    except Exception as e:
        print(f"plugins: {manifest.Event.MEETING_PROCESSED} failed ({type(e).__name__})", file=sys.stderr)
