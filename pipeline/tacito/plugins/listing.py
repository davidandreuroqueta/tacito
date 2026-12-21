from __future__ import annotations

import importlib.util
import shlex
from collections.abc import Callable, Iterable

from tacito import files
from tacito.json_types import JsonObject
from tacito.plugins import display, events, gallery, launch, manifest, state


def sdk_installed() -> bool:
    try:
        return importlib.util.find_spec("mcp") is not None
    except (ImportError, ValueError):
        return False


def _command_line(expand: Callable[[str], str], argv: list[str]) -> str:
    return shlex.join(expand(a) for a in argv)


def _variables(p: manifest.Plugin, declared: Iterable[str] = ()) -> list[str]:
    return sorted({*declared, *(f.key for f in p.user_config if f.sensitive)})


def _servers(p: manifest.Plugin, expand: Callable[[str], str]) -> list[JsonObject]:
    return [
        {
            "name": s.name,
            "kind": s.kind,
            "url": s.url,
            "command": _command_line(expand, [s.command or "", *s.args])
            if s.kind == manifest.ServerKind.STDIO
            else None,
            "env": _variables(p, s.env) if s.kind == manifest.ServerKind.STDIO else [],
            "headers": sorted(s.headers),
        }
        for s in p.servers.values()
    ]


def _hooks(p: manifest.Plugin, expand: Callable[[str], str]) -> list[JsonObject]:
    return [
        {
            "event": h.event,
            "index": h.index,
            "kind": h.kind,
            "label": h.label,
            "server": h.server,
            "tool": h.tool,
            "input": files.json_text(h.input, indent=2) if h.input else None,
            "match": h.match,
            "command": _command_line(expand, list(h.command)) if h.kind == manifest.HookKind.COMMAND else None,
            "env": _variables(p) if h.kind == manifest.HookKind.COMMAND else [],
        }
        for h in p.hooks
    ]


def describe(p: manifest.Plugin, bundled: frozenset[str] | None = None) -> JsonObject:
    expand = launch.expander(p, events.state_dir(p.name))
    names = gallery.bundled_names() if bundled is None else bundled
    return {
        "name": p.name,
        "version": p.version,
        "description": p.description,
        **display.fields(p),
        "source": "bundled" if p.name in names else "custom",
        "dir": p.root,
        "status": state.status(p),
        "hash": p.manifest_hash,
        "scopes": list(p.scopes),
        "servers": _servers(p, expand),
        "hooks": _hooks(p, expand),
        "user_config": state.describe_config(p),
        "last_error": state.last_error(p.name),
    }
