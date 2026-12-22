from __future__ import annotations

from enum import StrEnum
from typing import TypedDict

from tacito import strings, text
from tacito.json_types import JsonObject
from tacito.model_reply import list_or_empty, parse_minute, text_or_none, valid_date


class Author(StrEnum):
    NOTES = "notes"
    AI = "ai"


class Note(TypedDict):
    text: str
    at_s: int | None


class Point(TypedDict):
    text: str
    author: Author
    at_s: int | None


class Section(TypedDict):
    title: str
    points: list[Point]


def _note_point(note: Note) -> Point:
    return {"text": note["text"], "author": Author.NOTES, "at_s": note["at_s"]}


def points_of_section(s: JsonObject, notes: list[Note], *, used: set[int], limit: float) -> list[Point]:
    points: list[Point] = []
    for p in list_or_empty(s.get("points")):
        if not isinstance(p, dict) or not text_or_none(p.get("text")):
            continue
        n = p.get("note")
        if type(n) is int and 1 <= n <= len(notes) and n not in used:
            used.add(n)
            points.append(_note_point(notes[n - 1]))
        points.append(
            {"text": text.strip_dashes(p["text"]), "author": Author.AI, "at_s": parse_minute(p.get("minute"), limit)}
        )
    return points


def sections_from(raw: JsonObject, notes: list[Note], limit: float) -> list[Section]:
    used: set[int] = set()
    sections: list[Section] = []
    for s in list_or_empty(raw.get("sections")):
        points = points_of_section(s, notes, used=used, limit=limit) if isinstance(s, dict) else []
        if points:
            sections.append(
                {"title": text_or_none(s.get("title")) or strings.t("after.default_section"), "points": points}
            )
    loose = [_note_point(n) for i, n in enumerate(notes, 1) if i not in used]
    if loose:
        sections.append({"title": strings.t("after.other_notes"), "points": loose})
    return sections


def task_key(t: str) -> str:
    return " ".join(text.normalize_words(t))


def task_links(t: JsonObject) -> dict[str, JsonObject]:
    links = t.get("links")
    return links if isinstance(links, dict) else {}


def find_task(summary: JsonObject, task_id: object, text: str | None) -> JsonObject | None:
    tasks = [t for t in list_or_empty(summary.get("tasks")) if isinstance(t, dict)]
    if text is not None:
        tasks = [t for t in tasks if task_key(str(t.get("text", ""))) == task_key(text)]
    same_id = next((t for t in tasks if t.get("id") == task_id), None)
    return same_id or (tasks[0] if tasks and text is not None else None)


def _task(t: JsonObject, limit: float, old: JsonObject) -> JsonObject:
    return {
        "text": text_or_none(t.get("text")),
        "owner": text_or_none(t.get("owner")),
        "due": valid_date(t.get("due")),
        "at_s": parse_minute(t.get("minute"), limit),
        "done": bool(old.get("done")),
        "links": task_links(old),
    }


def tasks_from(raw: JsonObject, limit: float, previous: list[JsonObject]) -> list[JsonObject]:
    by_text = {task_key(str(t.get("text", ""))): t for t in previous}
    tasks: list[JsonObject] = []
    for t in list_or_empty(raw.get("tasks")):
        body = text_or_none(t.get("text")) if isinstance(t, dict) else None
        if not body:
            continue
        tasks.append({"id": len(tasks) + 1, **_task(t, limit, by_text.pop(task_key(body), {}))})
    for old in by_text.values():
        if task_links(old) or old.get("done"):
            tasks.append(dict(old, id=len(tasks) + 1, links=task_links(old)))
    return tasks
