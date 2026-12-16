from __future__ import annotations

import json
import os
import sys
from collections.abc import Callable, Collection
from datetime import datetime

from tacito import files, platforms
from tacito.json_types import JsonObject

LOG = "mcp-activity.json"
MAX_CLIENTS = 50
MAX_TEXT = 100
UNKNOWN_CLIENT = "unknown"
LOCK_TIMEOUT_S = 2.0

Answer = Callable[[object, JsonObject], JsonObject]


def log_path() -> str:
    return os.path.join(os.path.expanduser(platforms.data_dir()), LOG)


def _now() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def _short(value: object) -> str | None:
    return value[:MAX_TEXT] if isinstance(value, str) and value.strip() else None


def load() -> dict[str, JsonObject]:
    try:
        with open(log_path(), encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError):
        return {}
    clients = doc.get("clients") if isinstance(doc, dict) else None
    if not isinstance(clients, dict):
        return {}
    return {name: entry for name, entry in clients.items() if isinstance(entry, dict)}


def _count(entry: JsonObject, key: str) -> int:
    value = entry.get(key)
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


def _tools(entry: JsonObject, tool: str | None) -> dict[str, int]:
    known = entry.get("tools")
    counts = {key: _count(known, key) for key in known} if isinstance(known, dict) else {}
    if tool is not None:
        counts[tool] = counts.get(tool, 0) + 1
    return counts


def _updated(entry: JsonObject, *, version: str | None, tool: str | None, at: str) -> JsonObject:
    return {
        "version": version if version is not None else entry.get("version"),
        "first_seen": entry.get("first_seen") or at,
        "last_seen": at,
        "sessions": _count(entry, "sessions") + (1 if tool is None else 0),
        "calls": _count(entry, "calls") + (0 if tool is None else 1),
        "tools": _tools(entry, tool),
    }


def _kept(clients: dict[str, JsonObject]) -> dict[str, JsonObject]:
    newest = sorted(clients.items(), key=lambda item: str(item[1].get("last_seen") or ""), reverse=True)
    return dict(newest[:MAX_CLIENTS])


def record(name: str, version: str | None, tool: str | None = None) -> None:
    path = log_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with files.file_lock(path + ".lock", timeout=LOCK_TIMEOUT_S) as held:
        if not held:
            raise TimeoutError("activity log is locked")
        clients = load()
        clients[name] = {"name": name, **_updated(clients.get(name, {}), version=version, tool=tool, at=_now())}
        files.write_json_atomic(path, {"clients": _kept(clients)}, indent=2)


class Recorder:
    def __init__(self, tools: Collection[str]) -> None:
        self.tools = tools
        self.name = UNKNOWN_CLIENT
        self.version: str | None = None
        self.failed = False

    def _safely(self, tool: str | None) -> None:
        try:
            record(self.name, self.version, tool)
        except Exception as e:
            if not self.failed:
                print(f"mcp: activity log not written ({type(e).__name__})", file=sys.stderr)
            self.failed = True

    def seen(self, method: object, params: JsonObject) -> None:
        if method == "initialize":
            info = params.get("clientInfo")
            info = info if isinstance(info, dict) else {}
            self.name = _short(info.get("name")) or UNKNOWN_CLIENT
            self.version = _short(info.get("version"))
            self._safely(None)
        elif method == "tools/call":
            tool = params.get("name")
            if isinstance(tool, str) and tool in self.tools:
                self._safely(tool)

    def wrap(self, answer: Answer) -> Answer:
        def recorded(method: object, params: JsonObject) -> JsonObject:
            self.seen(method, params)
            return answer(method, params)

        return recorded
