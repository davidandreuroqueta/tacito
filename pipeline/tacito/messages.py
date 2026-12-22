from __future__ import annotations

import functools
import json
import os
import re
from collections.abc import Mapping
from pathlib import Path
from typing import Self

from tacito.json_types import JsonObject

LOCALES_DIR = Path(__file__).with_name("locales")
FALLBACK = "en"
UI_LANGUAGE = "TACITO_UI_LANGUAGE"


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


def lookup(code: str, key: str) -> object:
    node: object = _load(code)
    for part in key.split("."):
        if not isinstance(node, dict) or part not in node:
            return None
        node = node[part]
    return node


def text_in(code: str, key: str, fields: Mapping[str, object]) -> str:
    for candidate in (code if re.fullmatch(r"[a-z]{2,8}", code) else FALLBACK, FALLBACK):
        value = lookup(candidate, key)
        if isinstance(value, str):
            try:
                return value.format_map(_Keep(fields))
            except (ValueError, IndexError, AttributeError, KeyError):
                return value
    return key


class Message(str):
    __slots__ = ("translated",)
    translated: str

    def __new__(cls, english: str, translated: str) -> Self:
        made = super().__new__(cls, english)
        made.translated = translated
        return made


def ui() -> str:
    return os.environ.get(UI_LANGUAGE, FALLBACK).strip().lower()


def carried(error: Exception) -> str:
    said = error.args[0] if error.args else None
    return said if isinstance(said, Message) else str(error)


def shown(said: object) -> str:
    text = carried(said) if isinstance(said, Exception) else said
    return text.translated if isinstance(text, Message) else str(text)


def message(key: str, /, **fields: object) -> Message:
    path = f"error.{key}"
    translated = text_in(ui(), path, {name: shown(value) for name, value in fields.items()})
    return Message(text_in(FALLBACK, path, {name: str(value) for name, value in fields.items()}), translated)
