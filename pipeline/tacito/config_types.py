from __future__ import annotations

from tacito.json_types import JsonObject

TEXT, NUMBER, BOOLEAN, LIST, OBJECT, NULL = "text", "a number", "a boolean", "a list", "an object", "null"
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


def _one_of(kinds: tuple[str, ...]) -> str:
    shown = [k for k in kinds if k != NULL]
    return " or ".join(shown) + (" or null" if NULL in kinds else "")


def check_types(user: JsonObject, defaults: JsonObject, path: list[str] | None = None) -> None:
    for key, value in user.items():
        here = [*(path or []), key]
        default = defaults.get(key)
        allowed = _allowed(default, here)
        if allowed is not None and kind(value) not in allowed:
            raise ConfigError(f"{'.'.join(here)} must be {_one_of(allowed)}, not {kind(value)}")
        if isinstance(value, dict):
            check_types(value, default if isinstance(default, dict) else {}, here)
