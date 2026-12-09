from __future__ import annotations

import contextlib
import json
import re
from datetime import datetime

from tacito import text
from tacito.json_types import JsonList, JsonObject


def parse_model_json(out: str) -> JsonObject:
    start, end = out.find("{"), out.rfind("}")
    if start < 0 or end <= start:
        raise ValueError("the model did not return JSON")
    reply = json.loads(out[start : end + 1])
    if not isinstance(reply, dict):
        raise ValueError("the model did not return a JSON object")
    return reply


def parse_minute(mark: object, limit: float) -> int | None:
    g = re.fullmatch(r"(?:(\d{1,2}):)?(\d{1,2}):(\d{2})", str(mark or "").strip())
    if not g:
        return None
    seconds = int(g.group(1) or 0) * 3600 + int(g.group(2)) * 60 + int(g.group(3))
    return seconds if seconds <= limit + 60 else None


def valid_date(value: object) -> str | None:
    with contextlib.suppress(ValueError, TypeError):
        return datetime.strptime(str(value), "%Y-%m-%d").strftime("%Y-%m-%d")
    return None


def list_or_empty(v: object) -> JsonList:
    return v if isinstance(v, list) else []


def text_or_none(v: object) -> str | None:
    t = text.strip_dashes(v) if isinstance(v, str) else ""
    return t or None
