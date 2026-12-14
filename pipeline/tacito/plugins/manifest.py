from __future__ import annotations

import hashlib
import json
import os
import re

from tacito import config
from tacito.json_types import JsonObject
from tacito.plugins import declarations, display
from tacito.plugins.folder_digest import folder_digest
from tacito.plugins.model import (
    ConfigField,
    ConfigType,
    Event,
    Hook,
    HookKind,
    Plugin,
    PluginError,
    Scope,
    Server,
    ServerKind,
)

__all__ = [
    "ConfigField",
    "ConfigType",
    "Event",
    "Hook",
    "HookKind",
    "Plugin",
    "PluginError",
    "Scope",
    "Server",
    "ServerKind",
]

NAMESPACE = "io.github.davidandreuroqueta.tacito"
API = 1
EVENTS = tuple(Event)
MAX_MANIFEST_BYTES = 256 * 1024
NAME_RE = re.compile(r"^[a-z0-9]([a-z0-9.-]{0,62}[a-z0-9])?$")
INLINE_NAME = "config"


def _read(path: str) -> bytes:
    name = os.path.basename(path)
    if not os.path.isfile(path):
        raise PluginError(f"{name} is not a regular file")
    with open(path, "rb") as f:
        raw = f.read(MAX_MANIFEST_BYTES + 1)
    if len(raw) > MAX_MANIFEST_BYTES:
        raise PluginError(f"{name} is larger than 256 KB")
    return raw


def _object(raw: bytes, what: str) -> JsonObject:
    try:
        data = json.loads(raw)
    except ValueError as e:
        raise PluginError(f"{what} is not valid JSON: {e}") from e
    if not isinstance(data, dict):
        raise PluginError(f"{what} must be a JSON object")
    return data


def _check_name(name: object) -> str:
    if not isinstance(name, str) or not NAME_RE.match(name) or "--" in name or ".." in name:
        raise PluginError("invalid name: use 1-64 chars [a-z0-9.-], alphanumeric at both ends, no '--' or '..'")
    if name == INLINE_NAME:
        raise PluginError("name 'config' is reserved")
    return name


def _scopes(ext: JsonObject) -> tuple[Scope, ...]:
    scopes = ext.get("scopes", [])
    bad = [s for s in scopes if s not in tuple(Scope)] if isinstance(scopes, list) else ["?"]
    if bad:
        raise PluginError(f"unknown scope {bad[0]!r}")
    return tuple(Scope(s) for s in scopes)


def _servers(ext: JsonObject, mcp: JsonObject) -> dict[str, Server]:
    headers = ext.get("headers", {})
    if not isinstance(headers, dict):
        raise PluginError("headers must be an object")
    raw_servers = mcp.get("mcpServers", {})
    if not isinstance(raw_servers, dict):
        raise PluginError("mcpServers must be an object")
    return {
        n: declarations.server(n, s, declarations.strings(headers.get(n, {}), "headers"))
        for n, s in raw_servers.items()
    }


def _hooks(raw_hooks: JsonObject, servers: dict[str, Server]) -> list[Hook]:
    hooks: list[Hook] = []
    for event, items in raw_hooks.items():
        if event not in EVENTS:
            raise PluginError(f"unknown event {event!r}")
        if not isinstance(items, list):
            raise PluginError(f"hooks for {event} must be a list")
        hooks += [declarations.hook(Event(event), i, h, servers=servers) for i, h in enumerate(items)]
    return hooks


def _build(meta: JsonObject, root: str, *, ext: JsonObject, mcp: JsonObject, digest: str) -> Plugin:
    if ext.get("api", API) != API:
        raise PluginError("unsupported api")
    scopes = _scopes(ext)
    servers = _servers(ext, mcp)
    raw_hooks, raw_fields = ext.get("hooks", {}), ext.get("userConfig", {})
    if not isinstance(raw_hooks, dict) or not isinstance(raw_fields, dict):
        raise PluginError("hooks and userConfig must be objects")
    hooks = _hooks(raw_hooks, servers)
    if Scope.SEGMENTS not in scopes and any(h.match for h in hooks):
        raise PluginError("match hooks need the segments scope")
    fields = tuple(declarations.field(k, v) for k, v in raw_fields.items())
    return Plugin(
        meta["name"],
        str(meta.get("version", "")),
        str(meta.get("description", "")),
        root,
        scopes,
        fields,
        servers,
        tuple(hooks),
        digest,
        display.parse(ext, root),
    )


def load_plugin(root: str) -> Plugin:
    try:
        return _load(os.path.normpath(root))
    except PluginError:
        raise
    except (RecursionError, ValueError, TypeError, AttributeError) as e:
        raise PluginError(f"malformed manifest ({type(e).__name__})") from e


def _mcp_raw(root: str) -> bytes:
    for fname in ("mcp.json", ".mcp.json"):
        if os.path.exists(os.path.join(root, fname)):
            return _read(os.path.join(root, fname))
    return b""


def _load(root: str) -> Plugin:
    try:
        manifest_raw = _read(os.path.join(root, "plugin.json"))
        meta = _object(manifest_raw, "plugin.json")
        name = _check_name(meta.get("name"))
        if name != os.path.basename(root):
            raise PluginError("name must match the folder name")
        mcp_raw = _mcp_raw(root)
        mcp = _object(mcp_raw, "mcp file") if mcp_raw else {}
    except OSError as e:
        raise PluginError(f"cannot read plugin: {e.strerror}") from e
    extensions = meta.get("extensions", {})
    ext = extensions.get(NAMESPACE, {}) if isinstance(extensions, dict) else None
    if not isinstance(ext, dict):
        raise PluginError("extension must be an object")
    try:
        digest = folder_digest(root)
    except OSError as e:
        raise PluginError(f"cannot read plugin: {e.strerror}") from e
    return _build(meta, root, ext=ext, mcp=mcp, digest=digest)


def discover(plugins_dir: str) -> tuple[list[Plugin], dict[str, str]]:
    plugins, errors = [], {}
    base = os.path.expanduser(plugins_dir)
    for entry in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        path = os.path.join(base, entry)
        if entry.startswith(".") or not os.path.isdir(path):
            continue
        try:
            plugins.append(load_plugin(path))
        except (PluginError, OSError, ValueError, TypeError, RecursionError) as e:
            errors[entry] = str(e)
    return plugins, errors


def inline_plugin(cfg: JsonObject | None) -> Plugin | None:
    if not cfg:
        return None
    digest = hashlib.sha256(json.dumps(cfg, sort_keys=True).encode()).hexdigest()
    ext = {"api": API, "scopes": cfg.get("scopes", []), "hooks": cfg.get("hooks", {})}
    meta = {"name": INLINE_NAME, "description": "Inline plugin from config.json"}
    mcp = {"mcpServers": cfg.get("mcpServers", {})}
    return _build(meta, os.path.dirname(config.config_path()), ext=ext, mcp=mcp, digest=digest)
