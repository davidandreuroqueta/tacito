from __future__ import annotations

import functools
import re

from tacito import config
from tacito.messages import FALLBACK, LOCALES_DIR, lookup, text_in


def _current_language() -> str:
    try:
        return str(config.language()).strip().lower()
    except Exception:
        return FALLBACK


def t(key: str, **fmt: object) -> str:
    return text_in(_current_language(), key, fmt)


def language_name(code: str | None = None) -> str:
    code = (code if code is not None else _current_language()).strip().lower()
    names = lookup(FALLBACK, "language_names")
    name = names.get(code) if isinstance(names, dict) else None
    return name if isinstance(name, str) else code


@functools.cache
def patterns(key: str) -> list[re.Pattern[str]]:
    found: list[re.Pattern[str]] = []
    for path in sorted(LOCALES_DIR.glob("*.json")):
        value = lookup(path.stem, f"patterns.{key}")
        if isinstance(value, str):
            found.append(re.compile(value, re.IGNORECASE))
    return found


def matches(key: str, value: str) -> bool:
    return any(p.search(value) for p in patterns(key))
