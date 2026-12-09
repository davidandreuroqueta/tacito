from __future__ import annotations

import functools
import json
import re
from pathlib import Path

from tacito import config
from tacito.json_types import JsonObject

LOCALES_DIR = Path(__file__).with_name("locales")
FALLBACK = "en"


class _Keep(dict[str, object]):
    def __missing__(self, key: str) -> str:
        return "{" + key + "}"


@functools.cache
def _load(code: str) -> JsonObject:
    try:
        with open(LOCALES_DIR / f"{code}.json", encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError):
        return {}
    return doc if isinstance(doc, dict) else {}


def _lookup(code: str, key: str) -> object:
    node: object = _load(code)
    for part in key.split("."):
        if not isinstance(node, dict) or part not in node:
            return None
        node = node[part]
    return node


def _current_language() -> str:
    try:
        return str(config.language()).strip().lower()
    except Exception:
        return FALLBACK


def t(key: str, **fmt: object) -> str:
    code = _current_language()
    for candidate in (code if re.fullmatch(r"[a-z]{2,8}", code) else FALLBACK, FALLBACK):
        value = _lookup(candidate, key)
        if isinstance(value, str):
            try:
                return value.format_map(_Keep(fmt))
            except (ValueError, IndexError, AttributeError, KeyError):
                return value
    return key


def language_name(code: str | None = None) -> str:
    code = (code if code is not None else _current_language()).strip().lower()
    names = _lookup(FALLBACK, "language_names")
    name = names.get(code) if isinstance(names, dict) else None
    return name if isinstance(name, str) else code


@functools.cache
def patterns(key: str) -> list[re.Pattern[str]]:
    found: list[re.Pattern[str]] = []
    for path in sorted(LOCALES_DIR.glob("*.json")):
        value = _lookup(path.stem, f"patterns.{key}")
        if isinstance(value, str):
            found.append(re.compile(value, re.IGNORECASE))
    return found


def matches(key: str, value: str) -> bool:
    return any(p.search(value) for p in patterns(key))
