from __future__ import annotations

import json
import re
import unicodedata
import urllib.parse
from collections.abc import Callable

from tacito.settings_view import ENGINES, MODEL_KEYS, PROVIDERS

MAX_NAME = 80
MAX_STYLE = 2000
MAX_EMAIL = 200
MAX_MODEL = 100
MAX_URL = 300
EMAIL = re.compile(r"[^@\s]+@[^@\s]+\.[^@\s.]+")
LANGUAGES = ("en", "es")

Check = Callable[[object], object]


class InvalidValue(ValueError):
    pass


def _has_control(text: str) -> bool:
    return any(unicodedata.category(ch) == "Cc" for ch in text)


def _name(value: object) -> object:
    if not isinstance(value, str) or not value.strip() or len(value) > MAX_NAME or _has_control(value):
        raise InvalidValue(f"must be a non-empty single line of at most {MAX_NAME} characters")
    return value.strip()


def _one_of(choices: tuple[str, ...] | list[str]) -> Check:
    def check(value: object) -> object:
        if value not in choices:
            raise InvalidValue("must be one of " + ", ".join(choices))
        return value

    return check


def _boolean(value: object) -> object:
    if not isinstance(value, bool):
        raise InvalidValue("must be true or false")
    return value


def _style(value: object) -> object:
    if value is not None and (not isinstance(value, str) or len(value) > MAX_STYLE):
        raise InvalidValue(f"must be text of at most {MAX_STYLE} characters, or null")
    return value


def _email(value: object) -> object:
    if value is None:
        return None
    if not isinstance(value, str) or len(value) > MAX_EMAIL or not EMAIL.fullmatch(value):
        raise InvalidValue(f"must be an email address of at most {MAX_EMAIL} characters, or null")
    return value


def _model(value: object) -> object:
    if value is None:
        return None
    valid = isinstance(value, str) and 0 < len(value) <= MAX_MODEL
    if not valid or any(ch.isspace() for ch in str(value)) or _has_control(str(value)):
        raise InvalidValue(f"must be a model name of 1-{MAX_MODEL} characters without spaces, or null")
    return value


def _url(value: object) -> object:
    parsed = urllib.parse.urlsplit(value) if isinstance(value, str) else None
    valid = parsed is not None and parsed.scheme in ("http", "https") and bool(parsed.hostname)
    if not valid or len(str(value)) > MAX_URL or any(ch.isspace() for ch in str(value)) or _has_control(str(value)):
        raise InvalidValue(f"must be an http or https URL of at most {MAX_URL} characters")
    return value


CHECKS: dict[str, Check] = {
    "me": _name,
    "language": _one_of(LANGUAGES),
    "engine": _one_of(ENGINES),
    "use_calendar": _boolean,
    "voices.enabled": _boolean,
    "summary.enabled": _boolean,
    "summary.structured": _boolean,
    "email.style": _style,
    "email.my_email": _email,
    "llm.provider": _one_of(PROVIDERS),
    **{f"llm.models.{k}": _model for k in MODEL_KEYS},
    "llm.anthropic.base_url": _url,
    "llm.openai_compatible.base_url": _url,
}


def parse(key: str, raw: str) -> object:
    check = CHECKS.get(key)
    if check is None:
        raise InvalidValue(f"unknown setting {key}: use one of " + ", ".join(CHECKS))
    try:
        value = json.loads(raw)
    except ValueError:
        raise InvalidValue(f"{key}: the value must be JSON (a quoted string, true, false or null)") from None
    try:
        return check(value)
    except InvalidValue as e:
        raise InvalidValue(f"{key} {e}") from None
