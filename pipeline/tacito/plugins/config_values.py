from __future__ import annotations

import json
import math

from tacito.messages import message
from tacito.plugins import manifest
from tacito.plugins.manifest import ConfigType

Value = str | int | float | bool


def _number(text: str) -> int | float | None:
    try:
        number = float(text)
    except ValueError:
        return None
    if not math.isfinite(number):
        return None
    return int(number) if number.is_integer() and "." not in text and "e" not in text.lower() else number


def _boolean(value: object) -> bool | None:
    return value if isinstance(value, bool) else {"true": True, "false": False}.get(str(value).strip().lower())


def _numeric(value: object) -> int | float | None:
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return value
    return _number(value.strip()) if isinstance(value, str) else None


def typed(field: manifest.ConfigField, value: object) -> Value:
    kind = field.type
    if kind == ConfigType.STRING and isinstance(value, str):
        return value
    typed: Value | None = None
    if kind == ConfigType.BOOLEAN:
        typed = _boolean(value)
    elif kind == ConfigType.NUMBER:
        typed = _numeric(value)
    if typed is None:
        reason = message("must_be_a_boolean" if kind == ConfigType.BOOLEAN else "must_be_a_number")
        raise manifest.PluginError(message("setting", key=field.key, reason=reason))
    return typed


def display(value: object) -> str | None:
    if value is None or isinstance(value, str):
        return value
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    return json.dumps(value, ensure_ascii=False)
