from __future__ import annotations

from functools import reduce

from tacito.json_types import JsonObject
from tacito.messages import Message, message

TEXT, NUMBER, BOOLEAN = "kind_text", "kind_number", "kind_boolean"
LIST, OBJECT, NULL = "kind_list", "kind_object", "kind_null"
KIND_NAMES: dict[type, str] = {str: TEXT, list: LIST, dict: OBJECT, type(None): NULL}
DECLARED: dict[str, tuple[str, ...]] = {
    "corrections.*": (TEXT,),
    "email.style": (TEXT, LIST, NULL),
    "email.my_email": (TEXT, NULL),
    "live.engine": (TEXT, NULL),
    "plugins.inline": (OBJECT, NULL),
    "plugins.secrets.*": (OBJECT,),
    "plugins.secrets.*.*": (TEXT,),
    "llm.models.*": (TEXT, NULL),
    "llm.openai_compatible.api_key_secret": (TEXT, NULL),
}


class ConfigError(ValueError):
    pass


def kind(value: object) -> str:
    if isinstance(value, bool):
        return BOOLEAN
    if isinstance(value, (int, float)):
        return NUMBER
    return KIND_NAMES.get(type(value), type(value).__name__)


def _declared(path: list[str]) -> tuple[str, ...] | None:
    for pattern, kinds in DECLARED.items():
        parts = pattern.split(".")
        if len(parts) == len(path) and all(p in ("*", name) for p, name in zip(parts, path, strict=True)):
            return kinds
    return None


def _allowed(default: object, path: list[str]) -> tuple[str, ...] | None:
    declared = _declared(path)
    if declared is not None:
        return declared
    return None if default is None else (kind(default),)


def _one_of(kinds: tuple[str, ...]) -> Message:
    ordered = sorted(kinds, key=lambda each: each == NULL)
    return reduce(lambda first, second: message("either", first=first, second=second), map(message, ordered))


def check_types(user: JsonObject, defaults: JsonObject, path: list[str] | None = None) -> None:
    for key, value in user.items():
        here = [*(path or []), key]
        default = defaults.get(key)
        allowed = _allowed(default, here)
        if allowed is not None and kind(value) not in allowed:
            found = message(kind(value))
            raise ConfigError(message("config_type", key=".".join(here), expected=_one_of(allowed), found=found))
        if isinstance(value, dict):
            check_types(value, default if isinstance(default, dict) else {}, here)
