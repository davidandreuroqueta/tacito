from __future__ import annotations

import math
import os
import re
from enum import StrEnum
from urllib.parse import urlsplit

from tacito import config, legacy
from tacito.json_types import JsonObject
from tacito.plugins import manifest
from tacito.plugins.meeting_id import opaque_meeting_id
from tacito.plugins.model import Scope

MAX_CARDS = 20
MAX_FIELDS = 12
MAX_ID = 200
MAX_TEXT = 300
MAX_FIELD_TEXT = 200
MAX_URL = 2048
UNSAFE_URL_CHAR = re.compile(r"[\x00-\x20\x7f-\x9f]|\s")
SCOPE_OF_KEY = {
    "segments": Scope.SEGMENTS,
    "segment": Scope.SEGMENTS,
    "match": Scope.SEGMENTS,
    "tasks": Scope.TASKS,
    "task": Scope.TASKS,
    "open_tasks": Scope.TASKS,
    "summary": Scope.SUMMARY,
    "text": Scope.SUMMARY,
    "transcript": Scope.TRANSCRIPT,
    "notes": Scope.NOTES,
    "meetings": Scope.MEETING_META,
}


class CardState(StrEnum):
    OK = "ok"
    PENDING = "pending"
    ERROR = "error"


def meeting_block(folder: str, meta: JsonObject, *, scopes: tuple[Scope, ...], plugin: str) -> JsonObject:
    folder_name = os.path.basename(folder.rstrip("/"))
    if Scope.MEETING_META not in scopes:
        return {"id": opaque_meeting_id(folder_name, plugin)}
    start = meta.get("start")
    return {
        "id": folder_name,
        "title": meta.get("title"),
        "start": start,
        "date": start[:10] if isinstance(start, str) else None,
        "app": meta.get("app"),
        "participants": meta.get("participants"),
        "project": project_of(meta),
    }


def project_of(meta: JsonObject) -> str | None:
    project = meta.get("project")
    if not isinstance(project, str):
        return None
    name = " ".join(project.split())
    return name or None


def state_dir(name: str) -> str:
    data_dir: str = config.current()["plugins"]["data"]
    return os.path.join(os.path.expanduser(data_dir), name, "")


def _without_meeting_titles(tasks: object) -> object:
    if not isinstance(tasks, list):
        return tasks
    return [{k: v for k, v in t.items() if k != "meeting_title"} if isinstance(t, dict) else t for t in tasks]


def scoped(p: manifest.Plugin, data: JsonObject) -> JsonObject:
    allowed = {k: v for k, v in data.items() if SCOPE_OF_KEY.get(k) in p.scopes}
    if "open_tasks" in allowed and Scope.MEETING_META not in p.scopes:
        allowed["open_tasks"] = _without_meeting_titles(allowed["open_tasks"])
    return allowed


def envelope(
    p: manifest.Plugin, event: str, *, meeting: JsonObject | None, data: JsonObject, config: JsonObject
) -> JsonObject:
    return {
        "v": 1,
        "event": event,
        "meeting": meeting,
        "data": scoped(p, data),
        "config": config,
        "state_dir": state_dir(p.name),
    }


def _str(value: object, limit: int) -> str:
    return value[:limit] if isinstance(value, str) else ""


def _url(value: object) -> str | None:
    if not isinstance(value, str) or len(value) > MAX_URL or UNSAFE_URL_CHAR.search(value):
        return None
    try:
        parts = urlsplit(value)
    except ValueError:
        return None
    if parts.scheme.lower() in ("http", "https") and parts.netloc:
        return value
    return None


def _field(raw: object) -> dict[str, str] | None:
    if not isinstance(raw, dict):
        return None
    out: dict[str, str] = {}
    for key in ("label", "value"):
        v = raw.get(key)
        if isinstance(v, (int, float)) and not isinstance(v, bool):
            v = str(v)
        if not isinstance(v, str):
            return None
        out[key] = v[:MAX_FIELD_TEXT]
    return out


def _card(raw: object, *, plugin: str, event: str, default_at_s: float | None) -> JsonObject | None:
    if not isinstance(raw, dict):
        return None
    cid = raw.get("id")
    if not isinstance(cid, str) or not cid or len(cid) > MAX_ID:
        return None
    fields = raw.get("fields")
    fields = fields if isinstance(fields, list) else []
    clean_fields = [f for f in map(_field, fields[: MAX_FIELDS * 4]) if f][:MAX_FIELDS]
    at_s = raw.get("at_s")
    if not isinstance(at_s, (int, float)) or isinstance(at_s, bool) or not math.isfinite(at_s):
        at_s = default_at_s
    state = raw.get("state")
    return {
        "plugin": plugin,
        "event": event,
        "id": cid,
        "title": _str(raw.get("title"), MAX_TEXT),
        "subtitle": _str(raw.get("subtitle"), MAX_TEXT),
        "fields": clean_fields,
        "url": _url(raw.get("url")),
        "state": CardState(state) if state in tuple(CardState) else CardState.OK,
        "at_s": at_s,
    }


def clean_cards(raw: object, *, plugin: str, event: str, default_at_s: float | None = None) -> list[JsonObject]:
    if not isinstance(raw, list):
        return []
    cards = []
    for item in legacy.upgrade("live_cards", raw):
        card = _card(item, plugin=plugin, event=event, default_at_s=default_at_s)
        if card:
            cards.append(card)
            if len(cards) == MAX_CARDS:
                break
    return cards
