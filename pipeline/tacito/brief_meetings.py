from __future__ import annotations

import contextlib
import json
import os
import re
import sqlite3
import urllib.request
from dataclasses import dataclass
from datetime import datetime

from tacito import strings, text, voices


@dataclass(frozen=True)
class Meeting:
    folder: str
    date: str
    title: str
    participants: tuple[str, ...]
    summary: str


@dataclass(frozen=True)
class Event:
    title: str
    start: str
    end: str
    participants: tuple[str, ...]


def readonly_connection(index: str) -> sqlite3.Connection:
    return sqlite3.connect(f"file:{urllib.request.pathname2url(index)}?mode=ro", uri=True)


def _string_list(raw: str | None) -> tuple[str, ...]:
    with contextlib.suppress(ValueError, TypeError):
        value = json.loads(raw or "[]")
        if isinstance(value, list):
            return tuple(str(v) for v in value)
    return ()


def indexed_meetings(index: str) -> list[Meeting]:
    if not os.path.isfile(index):
        return []
    with contextlib.closing(readonly_connection(index)) as connection:
        rows = connection.execute(
            "SELECT r.folder, r.date, r.title, r.participants, COALESCE(t.summary, '') FROM meetings r "
            "LEFT JOIN texts t ON t.folder = r.folder ORDER BY r.date DESC"
        ).fetchall()
    return [Meeting(row[0], row[1] or "", row[2] or "", _string_list(row[3]), row[4] or "") for row in rows]


def parse_instant(value: str) -> datetime:
    moment = datetime.fromisoformat(value)
    return moment if moment.tzinfo else moment.astimezone()


def is_before(date_text: str, limit: datetime) -> bool:
    try:
        return parse_instant(date_text) < limit
    except ValueError:
        return False


def person_keys(name: str) -> set[str]:
    base = name.strip().lower().split("@", 1)[0]
    return {t for t in text.normalize_words(re.sub(r"[._+\-]", " ", base)) if len(t) >= 2 and not t.isdigit()}


def same_person(wanted: str, participant: str) -> bool:
    if wanted.strip().lower() == participant.strip().lower():
        return True
    keys = person_keys(wanted)
    return bool(keys) and keys <= person_keys(participant)


def _title_words(title: str) -> set[str]:
    return {w for w in text.normalize_words(title) if len(w) >= 3 and not strings.matches("stopwords", w)}


def similar_titles(a: str, b: str) -> bool:
    words_a, words_b = _title_words(a), _title_words(b)
    return bool(words_a and words_b) and len(words_a & words_b) / len(words_a | words_b) >= 0.5


def previous_meetings(meetings: list[Meeting], event: Event, limit: int = 5) -> list[Meeting]:
    people = voices.invitees_from_calendar(list(event.participants))
    before = parse_instant(event.start)
    needed = min(len(people), 2)

    def matches(meeting: Meeting) -> bool:
        shared = sum(1 for p in people if any(same_person(p, q) for q in meeting.participants))
        return (needed > 0 and shared >= needed) or similar_titles(event.title, meeting.title)

    return [candidate for candidate in meetings if is_before(candidate.date, before) and matches(candidate)][:limit]
