from __future__ import annotations

import json
import re

from tacito.json_types import JsonObject

MAX_DEPTH = 8
MARKER = re.compile(r"\{\{\s*([A-Za-z0-9_.]+)\s*\}\}")
_MISSING = object()


def _lookup(path: str, context: object) -> object:
    cur = context
    for part in path.split("."):
        if isinstance(cur, dict) and part in cur:
            cur = cur[part]
        elif isinstance(cur, list) and part.isdigit() and int(part) < len(cur):
            cur = cur[int(part)]
        else:
            return _MISSING
    return _MISSING if cur is None else cur


def _text(value: object) -> str:
    if isinstance(value, (list, dict)):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, bool):
        return "true" if value else "false"
    return str(value)


def _render(node: object, context: JsonObject, depth: int) -> object:
    if depth > MAX_DEPTH:
        return _MISSING
    if isinstance(node, str):
        whole = MARKER.fullmatch(node)
        if whole:
            return _lookup(whole.group(1), context)
        missing = False

        def sub(match: re.Match[str]) -> str:
            nonlocal missing
            value = _lookup(match.group(1), context)
            if value is _MISSING:
                missing = True
                return ""
            return _text(value)

        out = MARKER.sub(sub, node)
        return _MISSING if missing else out
    if isinstance(node, dict):
        pairs = ((k, _render(v, context, depth + 1)) for k, v in node.items())
        return {k: v for k, v in pairs if v is not _MISSING}
    if isinstance(node, list):
        items = (_render(v, context, depth + 1) for v in node)
        return [v for v in items if v is not _MISSING]
    return node


def render(template: object, context: JsonObject) -> object:
    out = _render(template, context, 1)
    return None if out is _MISSING else out


def render_object(template: object, context: JsonObject) -> JsonObject:
    out = render(template, context)
    return out if isinstance(out, dict) else {}


def map_result(mapping: JsonObject | None, response: JsonObject) -> JsonObject:
    return response if mapping is None else render_object(mapping, response)
