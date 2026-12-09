from __future__ import annotations

import json


def as_text(value: object) -> str:
    return value if isinstance(value, str) else ""


def as_texts(value: object) -> list[str]:
    return [x for x in value if isinstance(x, str)] if isinstance(value, list) else []


def minutes_of(seconds: object) -> int:
    return round(seconds / 60) if isinstance(seconds, (int, float)) and not isinstance(seconds, bool) else 0


def shown_date(date: object) -> str:
    return as_text(date)[:16].replace("T", " ")


def stored_people(people: object) -> list[str]:
    try:
        return as_texts(json.loads(as_text(people) or "[]"))
    except ValueError:
        return []
