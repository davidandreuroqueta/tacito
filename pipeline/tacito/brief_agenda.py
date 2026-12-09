from __future__ import annotations

import contextlib
import json
import os
import re
import shutil
import subprocess
from datetime import date

from tacito import config, legacy
from tacito.brief_meetings import Event, parse_instant
from tacito.brief_tasks import MAX_FILE, MAX_TEXT
from tacito.json_types import JsonObject

DEFAULT_ICALBUDDY = "/opt/homebrew/bin/icalBuddy"
MAX_PARTICIPANTS = 100


def agenda_files() -> list[str]:
    return [
        os.path.expanduser(f"{config.CONFIG_DIR}/today-agenda.json"),
        os.path.expanduser(f"{config.LEGACY_CONFIG_DIR}/{legacy.FILE_NAMES['today-agenda.json']}"),
    ]


def icalbuddy() -> str:
    return shutil.which("icalBuddy") or DEFAULT_ICALBUDDY


def validated_event(title: object, start: object, *, end: object, participants: object) -> Event:
    if not isinstance(title, str) or not isinstance(start, str) or not isinstance(end, str):
        raise ValueError("title, start and end must be text")
    if len(title) > MAX_TEXT:
        raise ValueError(f"title longer than {MAX_TEXT} characters")
    parse_instant(start)
    if end:
        parse_instant(end)
    if not isinstance(participants, (list, tuple)) or len(participants) > MAX_PARTICIPANTS:
        raise ValueError(f"participants: a list of up to {MAX_PARTICIPANTS}")
    people = tuple(" ".join(p.split())[:200] for p in participants if isinstance(p, str) and p.strip())
    return Event(" ".join(title.split()), start, end, people)


def agenda_from_json(path: str, day: date) -> list[Event] | None:
    try:
        if os.path.getsize(path) > MAX_FILE:
            return None
        with open(path, encoding="utf-8") as f:
            data = legacy.upgrade("today_agenda", json.load(f))
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict) or data.get("date") != day.isoformat() or not isinstance(data.get("events"), list):
        return None
    events = []
    for e in data["events"][:50]:
        with contextlib.suppress(ValueError, AttributeError):
            events.append(
                validated_event(
                    e.get("title"), e.get("start"), end=e.get("end") or "", participants=e.get("participants") or []
                )
            )
    return events


def parse_icalbuddy(output: str, day: date) -> list[Event]:
    raw: list[JsonObject] = []
    for line in output.splitlines()[:5000]:
        if line.startswith("@@ "):
            raw.append({"title": line[3:].strip()[:MAX_TEXT], "start": "", "end": "", "participants": []})
        elif raw and (match := re.search(r"\b(\d{1,2}:\d{2}) - (\d{1,2}:\d{2})\b", line)):
            raw[-1].update(
                start=f"{day.isoformat()}T{match.group(1):0>5}", end=f"{day.isoformat()}T{match.group(2):0>5}"
            )
        elif raw and line.strip().startswith("attendees:"):
            people = line.split(":", 1)[1].split(",")
            raw[-1]["participants"] = [p.strip() for p in people if p.strip()][:MAX_PARTICIPANTS]
    return [Event(row["title"], row["start"], row["end"], tuple(row["participants"])) for row in raw if row["start"]]


def agenda_from_icalbuddy(binary: str, day: date) -> list[Event] | None:
    if not os.access(binary, os.X_OK):
        return None
    try:
        completed = subprocess.run(
            [
                binary,
                "-nc",
                "-nrd",
                "-ea",
                "-b",
                "@@ ",
                "-iep",
                "title,datetime,attendees",
                "-po",
                "title,datetime,attendees",
                "-df",
                "%Y-%m-%d",
                "-tf",
                "%H:%M",
                f"eventsFrom:{day.isoformat()}",
                f"to:{day.isoformat()}",
            ],
            capture_output=True,
            text=True,
            timeout=20,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    return parse_icalbuddy(completed.stdout, day) if completed.returncode == 0 else None


def day_agenda(day: date, json_path: str | None, icalbuddy: str) -> tuple[list[Event], str]:
    for path in [json_path] if json_path else agenda_files():
        events = agenda_from_json(path, day)
        if events is not None:
            return events, "today-agenda.json"
    events = agenda_from_icalbuddy(icalbuddy, day)
    return (events, "icalBuddy") if events is not None else ([], "none")
