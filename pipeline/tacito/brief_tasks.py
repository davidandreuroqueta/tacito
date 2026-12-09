from __future__ import annotations

import os
import re
from datetime import datetime

from tacito import legacy, storage, strings
from tacito.brief_meetings import Meeting, is_before
from tacito.json_types import JsonObject

MAX_TEXT = 300
MAX_FILE = 1_000_000


def _saved_tasks(folder: str) -> list[tuple[str, str | None]] | None:
    older = [name for name, today in legacy.OLDER_FILES.items() if today == "summary.json"]
    for name in ("summary.json", *older):
        tasks = _tasks_in_file(folder, name)
        if tasks is not None:
            return tasks
    return None


def _tasks_in_file(folder: str, name: str) -> list[tuple[str, str | None]] | None:
    path = storage.path(folder, name)
    try:
        if os.path.getsize(path) > MAX_FILE:
            return None
    except OSError:
        return None
    data = storage.read_doc(folder, name, kind="summary", default=None)
    items = data.get("tasks") if isinstance(data, dict) else None
    if not isinstance(items, list):
        return None
    return [
        (t["text"][:MAX_TEXT], t["owner"][:200] if isinstance(t.get("owner"), str) else None)
        for t in items
        if isinstance(t, dict) and isinstance(t.get("text"), str) and t.get("done") is False
    ]


def tasks_in_summary(summary: str) -> list[str]:
    tasks = []
    for line in summary.splitlines():
        bullet = re.match(r"^\s*[-*]\s+(?:\[([ xX])\]\s*)?(.+)$", line)
        if not bullet or (bullet.group(1) or "").lower() == "x":
            continue
        item = bullet.group(2).strip()
        if bullet.group(1) == " " or strings.matches("task_signal", item):
            tasks.append(item[:MAX_TEXT])
    return tasks


def tasks_of(meeting: Meeting) -> list[JsonObject]:
    saved = _saved_tasks(meeting.folder)
    tasks = saved if saved is not None else [(t, None) for t in tasks_in_summary(meeting.summary)]
    return [
        {"text": t, "owner": owner, "date": meeting.date[:10], "title": meeting.title, "folder": meeting.folder}
        for t, owner in tasks
    ]


def open_tasks(meetings: list[Meeting], since: datetime | None = None) -> list[JsonObject]:
    chosen = [meeting for meeting in meetings if since is None or not is_before(meeting.date, since)]
    return [t for meeting in chosen for t in tasks_of(meeting)]
