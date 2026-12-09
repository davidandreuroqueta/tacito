from __future__ import annotations

import sys
from datetime import date, datetime, timedelta

from tacito import strings, text
from tacito.brief_agenda import day_agenda
from tacito.brief_meetings import Event, Meeting, indexed_meetings, previous_meetings
from tacito.brief_tasks import open_tasks
from tacito.json_types import JsonObject
from tacito.plugins import host as plugin_host

OPEN_TASKS_DAYS = 14
TASKS_SHOWN = 8
TASK_CHARS = 160


def short_date(date_text: str) -> str:
    try:
        parsed_day = date.fromisoformat(date_text[:10])
    except ValueError:
        return date_text[:10]
    return f"{parsed_day.day} {strings.t('brief.months').split()[parsed_day.month - 1]}"


def day_text(day: date, events: list[Event], meetings: list[Meeting]) -> tuple[str, list[JsonObject]]:
    events = sorted(events, key=lambda e: e.start)
    count_text = {0: strings.t("brief.day_no_meetings"), 1: strings.t("brief.day_one_meeting")}.get(
        len(events), strings.t("brief.day_meetings", count=len(events))
    )
    lines = [strings.t("brief.day_greeting", date=short_date(day.isoformat()), meetings=count_text)]
    for e in events:
        previous = previous_meetings(meetings, e, limit=1)
        lines.append(
            f"• {e.start[11:16]} {e.title}"
            + (" " + strings.t("brief.day_last", date=short_date(previous[0].date)) if previous else "")
        )
    since = datetime.combine(day - timedelta(days=OPEN_TASKS_DAYS), datetime.min.time()).astimezone()
    tasks = open_tasks(meetings, since)
    if tasks:
        lines += ["", strings.t("brief.day_open_tasks", count=len(tasks))]
        lines += [f"• {t['text'][:TASK_CHARS]} ({short_date(t['date'])})" for t in tasks[:TASKS_SHOWN]]
    return text.strip_dashes("\n".join(lines)).replace("**", "*"), tasks


def daily_brief(day: date, *, agenda: str | None, icalbuddy: str, index: str, send: bool) -> JsonObject:
    events, source = day_agenda(day, agenda, icalbuddy)
    body, tasks = day_text(day, events, indexed_meetings(index))
    results = []
    if send and (events or tasks):
        data = {
            "text": body,
            "meetings": [{"title": e.title, "start": e.start, "end": e.end} for e in events],
            "open_tasks": [
                {"text": t["text"], "owner": t["owner"], "date": t["date"], "meeting_title": t["title"]} for t in tasks
            ],
        }
        results = [
            {"plugin": o.plugin, "ok": o.ok, "error": o.error}
            for o in plugin_host.dispatch("brief.daily", meeting_dir=None, data=data)
        ]
        if not results:
            print("brief.daily: no active plugin handles it", file=sys.stderr)
    return {
        "ok": True,
        "text": body,
        "agenda_source": source,
        "sent": any(result["ok"] for result in results),
        "plugins": results,
        "meetings": [{"title": e.title, "start": e.start, "end": e.end} for e in events],
        "open_tasks": tasks,
    }
