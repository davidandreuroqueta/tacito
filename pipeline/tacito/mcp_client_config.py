from __future__ import annotations

import glob
import json
import os
import tomllib
from collections.abc import Callable, Iterator

from tacito import platforms
from tacito.json_types import JsonObject

SERVER_NAME = "tacito"
SERVER_ARGS = "-m tacito mcp"

Finder = Callable[[], str | None]


def _home(*parts: str) -> str:
    return os.path.join(os.path.expanduser("~"), *parts)


def _support(*parts: str) -> str:
    return os.path.join(os.path.expanduser(platforms.other_apps_dir()), *parts)


def _json(path: str) -> JsonObject:
    try:
        with open(path, encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError, UnicodeDecodeError):
        return {}
    return doc if isinstance(doc, dict) else {}


def _toml(path: str) -> JsonObject:
    try:
        with open(path, "rb") as f:
            return tomllib.load(f)
    except (OSError, tomllib.TOMLDecodeError, UnicodeDecodeError):
        return {}


def _launch_line(entry: object) -> str:
    if not isinstance(entry, dict):
        return ""
    command = entry.get("command")
    parts = command if isinstance(command, list) else [command]
    args = entry.get("args")
    parts = parts + (args if isinstance(args, list) else [])
    return " ".join(part for part in parts if isinstance(part, str))


def has_tacito(servers: object) -> bool:
    if not isinstance(servers, dict):
        return False
    return SERVER_NAME in servers or any(SERVER_ARGS in _launch_line(entry) for entry in servers.values())


def _section(doc: JsonObject, *keys: str) -> object:
    node: object = doc
    for key in keys:
        node = node.get(key) if isinstance(node, dict) else None
    return node


def _claude_code_files() -> Iterator[str]:
    custom = os.environ.get("CLAUDE_CONFIG_DIR")
    if custom:
        yield os.path.join(os.path.expanduser(custom), ".claude.json")
    yield _home(".claude.json")
    yield from sorted(glob.glob(_home(".claude*", ".claude.json")))


def _claude_code_has_tacito(doc: JsonObject) -> bool:
    projects = doc.get("projects")
    scopes = list(projects.values()) if isinstance(projects, dict) else []
    return any(has_tacito(_section(scope, "mcpServers")) for scope in [doc, *scopes] if isinstance(scope, dict))


def claude_code() -> str | None:
    seen: set[str] = set()
    for path in _claude_code_files():
        if path in seen:
            continue
        seen.add(path)
        if _claude_code_has_tacito(_json(path)):
            return path
    return None


def _found(path: str, read: Callable[[str], JsonObject], *keys: tuple[str, ...]) -> str | None:
    doc = read(path)
    return path if any(has_tacito(_section(doc, *key)) for key in keys) else None


def claude_desktop() -> str | None:
    return _found(_support("Claude", "claude_desktop_config.json"), _json, ("mcpServers",))


def codex() -> str | None:
    return _found(_home(".codex", "config.toml"), _toml, ("mcp_servers",))


def cursor() -> str | None:
    return _found(_home(".cursor", "mcp.json"), _json, ("mcpServers",))


def vscode() -> str | None:
    found = _found(_support("Code", "User", "mcp.json"), _json, ("servers",))
    return found or _found(_support("Code", "User", "settings.json"), _json, ("mcp", "servers"), ("mcp.servers",))


def gemini() -> str | None:
    return _found(_home(".gemini", "settings.json"), _json, ("mcpServers",))


def opencode() -> str | None:
    return _found(_home(".config", "opencode", "opencode.json"), _json, ("mcp",))


FINDERS: dict[str, Finder | None] = {
    "claude-code": claude_code,
    "claude-desktop": claude_desktop,
    "codex": codex,
    "cursor": cursor,
    "vscode": vscode,
    "gemini": gemini,
    "devin": None,
    "opencode": opencode,
}
