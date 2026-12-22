from __future__ import annotations

import os
from datetime import datetime

from tacito import json_line, storage
from tacito.json_types import JsonObject
from tacito.messages import message, shown
from tacito.plugins import events, host, manifest, state

EVENT = manifest.Event.MEETING_SEND
SENDS_KEY = "sends"
PENDING = "pending"
SENT = "sent"
ERROR = "error"


class _Unavailable(LookupError):
    pass


def _now() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def _hook(plugin_name: str, hook_index: int) -> tuple[manifest.Plugin, manifest.Hook]:
    plugin = next((p for p in state.enabled_plugins() if p.name == plugin_name), None)
    if plugin is None:
        raise _Unavailable(message("plugin_not_enabled", name=plugin_name))
    hook = next((h for h in plugin.hooks_for(EVENT) if h.index == hook_index), None)
    if hook is None:
        raise _Unavailable(f"plugin {plugin_name} has no {EVENT} hook {hook_index}")
    return plugin, hook


def _sends(meta: JsonObject) -> dict[str, JsonObject]:
    raw = meta.get(SENDS_KEY)
    return {str(k): v for k, v in raw.items() if isinstance(v, dict)} if isinstance(raw, dict) else {}


def _record(folder: str, plugin_name: str, entry: JsonObject) -> None:
    def change(meta: JsonObject) -> None:
        meta[SENDS_KEY] = _sends(meta) | {plugin_name: entry}

    storage.update_meta(folder, change)


def _entry(hook_index: int, status: str, *, error: str | None = None, detail: str | None = None) -> JsonObject:
    entry: JsonObject = {"hook": hook_index, "state": status, "at": _now()}
    if error is not None:
        entry["error"] = error
    if detail is not None:
        entry["detail"] = detail
    return entry


def _detail(cards: list[JsonObject]) -> str | None:
    first = next((c for c in cards if c.get("subtitle") or c.get("title")), None)
    if first is None:
        return None
    value = first.get("subtitle") or first.get("title")
    return value if isinstance(value, str) else None


def _deliver(folder: str, plugin: manifest.Plugin, hook: manifest.Hook) -> JsonObject:
    meeting = host.meeting_for(plugin, folder)
    [outcome] = host.run_safely(plugin, hook, meeting=meeting, data=host.meeting_data(folder))
    host.record_outcomes(plugin.name, EVENT, [outcome])
    if not outcome.ok:
        entry = _entry(hook.index, ERROR, error=outcome.error or "failed")
        _record(folder, plugin.name, entry)
        return {"ok": False, "plugin": plugin.name, **entry}
    cards = events.clean_cards(outcome.output.get("cards"), plugin=plugin.name, event=EVENT)
    host.store_cards(folder, cards)
    entry = _entry(hook.index, SENT, detail=_detail(cards))
    _record(folder, plugin.name, entry)
    return {"ok": True, "plugin": plugin.name, **entry}


def request(folder: str, plugin_name: str, *, hook_index: int = 0) -> JsonObject:
    if not os.path.isfile(os.path.join(folder, "meta.json")):
        return {"ok": False, "plugin": plugin_name, "error": "not a meeting folder"}
    try:
        plugin, hook = _hook(plugin_name, hook_index)
    except _Unavailable as e:
        return {"plugin": plugin_name, **json_line.failure(e)}
    waiting = False

    def mark(meta: JsonObject) -> None:
        nonlocal waiting
        waiting = not meta.get("plugins_processed")
        if waiting:
            meta[SENDS_KEY] = _sends(meta) | {plugin_name: _entry(hook_index, PENDING)}

    storage.update_meta(folder, mark)
    if waiting:
        return {"ok": True, "plugin": plugin_name, **_sends(storage.read_meta(folder))[plugin_name]}
    return _deliver(folder, plugin, hook)


def send_pending(folder: str) -> None:
    for name, entry in _sends(storage.read_meta(folder)).items():
        if entry.get("state") != PENDING:
            continue
        hook_index = entry.get("hook")
        index = hook_index if isinstance(hook_index, int) and not isinstance(hook_index, bool) else 0
        try:
            plugin, hook = _hook(name, index)
        except _Unavailable as e:
            _record(folder, name, _entry(index, ERROR, error=shown(e)))
            continue
        _deliver(folder, plugin, hook)
