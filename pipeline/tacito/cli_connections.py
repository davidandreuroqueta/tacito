from __future__ import annotations

import json
from collections.abc import Callable

from tacito import mcp_activity, mcp_client_config
from tacito.json_types import JsonObject

CLIENT_NAMES: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("claude-desktop", ("claude-ai", "local-agent-mode", "claude desktop", "claude-desktop")),
    ("claude-code", ("claude-code", "claude code")),
    ("cursor", ("cursor",)),
    ("vscode", ("visual studio code", "code - oss", "vscode", "vs code")),
    ("codex", ("codex",)),
    ("gemini", ("gemini",)),
    ("devin", ("devin",)),
    ("opencode", ("opencode",)),
)
ACTIVITY_FIELDS = ("name", "version", "first_seen", "last_seen", "sessions", "calls")


def client_id(name: str) -> str | None:
    lowered = name.lower()
    return next((ident for ident, parts in CLIENT_NAMES if any(part in lowered for part in parts)), None)


def _text(entry: JsonObject, key: str) -> str | None:
    value = entry.get(key)
    return value if isinstance(value, str) else None


def _number(entry: JsonObject, key: str) -> int:
    value = entry.get(key)
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


def activity_of(entry: JsonObject) -> JsonObject:
    return {
        "name": _text(entry, "name"),
        "version": _text(entry, "version"),
        "first_seen": _text(entry, "first_seen"),
        "last_seen": _text(entry, "last_seen"),
        "sessions": _number(entry, "sessions"),
        "calls": _number(entry, "calls"),
    }


def _merged(entries: list[JsonObject]) -> JsonObject:
    if not entries:
        return {"connected": False, **dict.fromkeys(ACTIVITY_FIELDS[:4]), "sessions": 0, "calls": 0}
    latest = max(entries, key=lambda e: e["last_seen"] or "")
    firsts = [e["first_seen"] for e in entries if e["first_seen"]]
    return {
        "connected": True,
        "name": latest["name"],
        "version": latest["version"],
        "first_seen": min(firsts) if firsts else None,
        "last_seen": latest["last_seen"],
        "sessions": sum(e["sessions"] for e in entries),
        "calls": sum(e["calls"] for e in entries),
    }


def _configured(ident: str) -> JsonObject:
    finder = mcp_client_config.FINDERS[ident]
    if finder is None:
        return {"configured": None, "config_path": None}
    path = finder()
    return {"configured": path is not None, "config_path": path}


def connections() -> JsonObject:
    grouped: dict[str, list[JsonObject]] = {ident: [] for ident in mcp_client_config.FINDERS}
    unknown: list[JsonObject] = []
    for name, entry in mcp_activity.load().items():
        activity = activity_of({**entry, "name": _text(entry, "name") or name})
        ident = client_id(activity["name"])
        (grouped[ident] if ident is not None else unknown).append(activity)
    clients = [{"id": ident, **_configured(ident), **_merged(grouped[ident])} for ident in grouped]
    unknown.sort(key=lambda e: e["last_seen"] or "", reverse=True)
    return {"ok": True, "clients": clients, "unknown": unknown}


def run_connections(args: list[str]) -> int:
    print(json.dumps(connections(), ensure_ascii=False))
    return 0


CONNECTIONS_COMMANDS: dict[str, Callable[[list[str]], int]] = {"connections": run_connections}
