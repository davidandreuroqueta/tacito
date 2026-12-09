from __future__ import annotations

import json

from tacito import legacy


class Conflict(ValueError):
    pass


def _indent(text: str) -> int | None:
    for line in text.splitlines()[1:]:
        stripped = line.lstrip(" ")
        if stripped:
            return len(line) - len(stripped)
    return None


def _upgrade(kind: str, doc: object) -> object:
    if legacy.has_conflict(kind, doc):
        raise Conflict
    return legacy.upgrade(kind, doc)


def _upgraded_document(text: str, kind: str) -> str:
    doc = _upgrade(kind, json.loads(text))
    out = json.dumps(doc, ensure_ascii=False, indent=_indent(text), sort_keys=kind == "meta")
    return out + "\n" if text.endswith("\n") else out


def _upgraded_lines(text: str, kind: str) -> str:
    lines = []
    for line in text.splitlines(keepends=True):
        body = line.rstrip("\r\n")
        if body.strip():
            body = json.dumps(_upgrade(kind, json.loads(body)), ensure_ascii=False)
        lines.append(body + line[len(line.rstrip("\r\n")) :])
    return "".join(lines)


def upgraded_bytes(original: bytes, name: str, kind: str) -> bytes:
    text = original.decode("utf-8")
    new = _upgraded_lines(text, kind) if name.endswith(".jsonl") else _upgraded_document(text, kind)
    return original if _same_data(text, new, name) else new.encode("utf-8")


def _same_data(old: str, new: str, name: str) -> bool:
    if name.endswith(".jsonl"):
        return [json.loads(x) for x in old.splitlines() if x.strip()] == [
            json.loads(x) for x in new.splitlines() if x.strip()
        ]
    return bool(json.loads(old) == json.loads(new))
