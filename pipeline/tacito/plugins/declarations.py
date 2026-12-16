from __future__ import annotations

import dataclasses
import re
from urllib.parse import urlparse

from tacito.json_types import JsonObject
from tacito.plugins.model import ConfigField, ConfigType, Event, Hook, HookKind, PluginError, Server, ServerKind

MAX_MATCH_CHARS = 500
LOOPBACK = ("localhost", "127.0.0.1", "::1")
KEY_RE = re.compile(r"^[A-Z_][A-Z0-9_]{0,63}$")
FIELD_KEYS = {"type", "title", "description", "sensitive", "required", "default"}
HTTP_TYPES = ("streamable-http", "http")

DEFAULT_TYPES: dict[str, tuple[type, ...]] = {
    ConfigType.STRING: (str,),
    ConfigType.NUMBER: (int, float),
    ConfigType.BOOLEAN: (bool,),
}


def _check_url(url: object) -> str:
    try:
        parsed = urlparse(url) if isinstance(url, str) else None
    except ValueError:
        parsed = None
    ok = (
        parsed
        and parsed.hostname
        and (parsed.scheme == "https" or (parsed.scheme == "http" and parsed.hostname in LOOPBACK))
    )
    if not ok or not isinstance(url, str):
        raise PluginError("invalid url: must be absolute https:// (http:// only on loopback)")
    return url


def strings(value: object, what: str) -> dict[str, str]:
    if not isinstance(value, dict) or not all(isinstance(k, str) and isinstance(v, str) for k, v in value.items()):
        raise PluginError(f"{what} must map strings to strings")
    return dict(value)


def server(name: str, raw: object, headers: dict[str, str]) -> Server:
    if not isinstance(raw, dict):
        raise PluginError(f"server {name} must be an object")
    kind = raw.get("type") or (ServerKind.STDIO if "command" in raw else None)
    if kind == "sse":
        raise PluginError("sse servers are not supported")
    if kind in HTTP_TYPES:
        return Server(name, ServerKind.HTTP, None, (), {}, _check_url(raw.get("url")), headers)
    command = raw.get("command")
    if kind != ServerKind.STDIO or not isinstance(command, str) or not command:
        raise PluginError(f"server {name}: unknown type or missing command")
    args = raw.get("args", [])
    if not isinstance(args, list) or not all(isinstance(a, str) for a in args):
        raise PluginError(f"server {name}: args must be a list of strings")
    return Server(name, ServerKind.STDIO, command, tuple(args), strings(raw.get("env", {}), "env"), None, {})


def _check_match(event: Event, kind: HookKind, match: object) -> str | None:
    if match is None:
        return None
    if event != Event.LIVE_SEGMENTS or kind != HookKind.MCP_TOOL:
        raise PluginError("match is only allowed on live.segments mcp_tool hooks")
    try:
        if not isinstance(match, str) or len(match) > MAX_MATCH_CHARS:
            raise ValueError
        re.compile(match)
    except (ValueError, re.error) as e:
        raise PluginError("invalid match: must be a regex of at most 500 characters") from e
    return match


def _command_hook(base: Hook, raw: JsonObject) -> Hook:
    argv = raw.get("command")
    if not (isinstance(argv, list) and argv and all(isinstance(a, str) and a for a in argv)):
        raise PluginError("command must be a non-empty list of non-empty strings")
    return dataclasses.replace(base, command=tuple(argv))


def _tool_hook(base: Hook, raw: JsonObject, servers: dict[str, Server]) -> Hook:
    where = f"{base.event}[{base.index}]"
    name, tool = raw.get("server"), raw.get("tool")
    if not isinstance(name, str) or name not in servers:
        raise PluginError(f"hook {where} uses unknown server {name!r}")
    if not isinstance(tool, str) or not tool:
        raise PluginError(f"hook {where} needs a tool")
    inputs, result = raw.get("input", {}), raw.get("result")
    if not isinstance(inputs, dict) or not (result is None or isinstance(result, dict)):
        raise PluginError(f"hook {where}: input and result must be objects")
    return dataclasses.replace(base, server=name, tool=tool, input=inputs, result=result)


def hook(event: Event, index: int, raw: object, *, servers: dict[str, Server]) -> Hook:
    if not isinstance(raw, dict):
        raise PluginError(f"{event}[{index}] must be an object")
    kind, label = raw.get("type"), raw.get("label")
    if kind not in tuple(HookKind):
        raise PluginError(f"unknown hook type {kind!r} in {event}")
    kind = HookKind(kind)
    if event in (Event.TASK_SEND, Event.MEETING_SEND) and not (isinstance(label, str) and label):
        raise PluginError(f"{event} hooks need a label")
    label = label if isinstance(label, str) else None
    base = Hook(event, index, kind, label, None, None, {}, None, _check_match(event, kind, raw.get("match")), ())
    return _command_hook(base, raw) if kind == HookKind.COMMAND else _tool_hook(base, raw, servers)


def _check_default(key: str, kind: ConfigType, default: object) -> None:
    wrong_number = kind == ConfigType.NUMBER and isinstance(default, bool)
    if default is not None and (wrong_number or not isinstance(default, DEFAULT_TYPES[kind])):
        raise PluginError(f"userConfig {key}: default must be a {kind}")


def field(key: str, raw: object) -> ConfigField:
    if not KEY_RE.match(key):
        raise PluginError(f"userConfig key {key!r} must match [A-Z_][A-Z0-9_]{{0,63}}")
    if not isinstance(raw, dict):
        raise PluginError(f"userConfig {key} must be an object")
    extra = set(raw) - FIELD_KEYS
    if extra:
        raise PluginError(f"userConfig {key}: unknown keys {sorted(extra)}")
    title = raw.get("title")
    if raw.get("type") not in tuple(ConfigType) or not isinstance(title, str):
        raise PluginError(f"userConfig {key}: needs type (string|number|boolean) and title")
    kind = ConfigType(raw["type"])
    _check_default(key, kind, raw.get("default"))
    sensitive, required = raw.get("sensitive", False), raw.get("required", False)
    if not isinstance(sensitive, bool) or not isinstance(required, bool):
        raise PluginError(f"userConfig {key}: sensitive and required must be booleans")
    return ConfigField(key, kind, title, str(raw.get("description", "")), sensitive, required, raw.get("default"))
