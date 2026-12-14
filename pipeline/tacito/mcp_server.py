import contextlib
import json
import os
import sqlite3
import sys
from collections.abc import Callable
from dataclasses import dataclass
from typing import BinaryIO, TextIO

from tacito import brief, config, index, json_line, mcp_activity, storage
from tacito import mcp_protocol as protocol
from tacito.json_types import JsonObject
from tacito.mcp_protocol import InvalidParams, UnknownMethod

MAX_TRANSCRIPT = 200_000
MAX_TASKS = 100
MAX_SEEN_AS = 10
MAX_PERSON_MEETINGS = 20
MAX_PERSON_TASKS = 30
DEFAULT_LIMIT = 10
MAX_LIMIT = 50


def _schema(properties: JsonObject, required: list[str]) -> JsonObject:
    return {"type": "object", "properties": properties, "required": required, "additionalProperties": False}


TOOLS = [
    {
        "name": "search_meetings",
        "description": "Searches every meeting recorded with Tácito (title, participants, summary, transcript, notes). "
        "Returns folder, date, title, participants and a snippet with the match.",
        "inputSchema": _schema(
            {
                "query": {"type": "string", "description": "Words to look for"},
                "limit": {"type": "integer", "minimum": 1, "maximum": MAX_LIMIT, "default": DEFAULT_LIMIT},
            },
            ["query"],
        ),
    },
    {
        "name": "transcript",
        "description": "Full transcript (with summary and notes) of a meeting, by its folder.",
        "inputSchema": _schema(
            {"folder": {"type": "string", "description": "Folder as search_meetings returns it"}}, ["folder"]
        ),
    },
    {
        "name": "open_tasks",
        "description": "Open tasks from the meetings (summary.json or summary.md), optionally for one person.",
        "inputSchema": _schema({"person": {"type": "string", "description": "Name or email"}}, []),
    },
    {
        "name": "person",
        "description": "Profile of a person: meetings with them, first and last, and the open tasks of those meetings.",
        "inputSchema": _schema({"name": {"type": "string", "description": "Name or email"}}, ["name"]),
    },
]


@dataclass(frozen=True)
class Sources:
    index: str
    root: str


def _text(args: JsonObject, key: str) -> str:
    value = args.get(key)
    if not isinstance(value, str) or not value.strip() or len(value) > brief.MAX_TEXT:
        raise ValueError(f"'{key}' must be text of 1 to {brief.MAX_TEXT} characters")
    return value.strip()


def _optional_text(args: JsonObject, key: str) -> str | None:
    return None if args.get(key) is None else _text(args, key)


def _limit(args: JsonObject) -> int:
    value = args.get("limit", DEFAULT_LIMIT)
    if isinstance(value, bool) or not isinstance(value, int) or not 1 <= value <= MAX_LIMIT:
        raise ValueError("'limit' must be an integer between 1 and 50")
    return value


def search_meetings(sources: Sources, args: JsonObject) -> JsonObject:
    query, limit = _text(args, "query"), _limit(args)
    if not os.path.isfile(sources.index):
        return {"meetings": []}
    with contextlib.closing(brief.readonly_connection(sources.index)) as connection:
        rows = index.search_rows(connection, query, limit)
    return {"meetings": [index.row_dict(row, row[8] or None) for row in rows]}


def safe_folder(root: str, folder: str) -> str:
    base = os.path.realpath(root)
    path = os.path.realpath(folder if os.path.isabs(folder) else os.path.join(base, folder))
    if os.path.dirname(path) != base or not os.path.isfile(os.path.join(path, "meta.json")):
        raise ValueError("unknown folder: use the one search_meetings returns")
    return path


def transcript(sources: Sources, args: JsonObject) -> JsonObject:
    path = safe_folder(sources.root, _text(args, "folder"))
    for name in ("transcript.md", "notes.md"):
        with contextlib.suppress(FileNotFoundError):
            with open(storage.path(path, name), encoding="utf-8", errors="replace") as fh:
                content = fh.read(MAX_TRANSCRIPT + 1)
            return {
                "folder": path,
                "file": name,
                "text": content[:MAX_TRANSCRIPT],
                "truncated": len(content) > MAX_TRANSCRIPT,
            }
    raise ValueError("that meeting has no transcript or notes")


def _meetings_of(meetings: list[brief.Meeting], person_name: str) -> list[brief.Meeting]:
    return [meeting for meeting in meetings if any(brief.same_person(person_name, p) for p in meeting.participants)]


def open_tasks(sources: Sources, args: JsonObject) -> JsonObject:
    person_name = _optional_text(args, "person")
    meetings = brief.indexed_meetings(sources.index)
    if person_name is None:
        return {"tasks": brief.open_tasks(meetings)[:MAX_TASKS]}
    keys = brief.person_keys(person_name)
    theirs = {meeting.folder for meeting in _meetings_of(meetings, person_name)}
    tasks = [
        t
        for t in brief.open_tasks(meetings)
        if t["folder"] in theirs
        or (keys and keys <= brief.person_keys(t["text"]))
        or (t["owner"] and brief.same_person(person_name, t["owner"]))
    ]
    return {"person": person_name, "tasks": tasks[:MAX_TASKS]}


def person(sources: Sources, args: JsonObject) -> JsonObject:
    name = _text(args, "name")
    theirs = _meetings_of(brief.indexed_meetings(sources.index), name)
    seen_as = sorted({p for meeting in theirs for p in meeting.participants if brief.same_person(name, p)})
    return {
        "name": name,
        "seen_as": seen_as[:MAX_SEEN_AS],
        "total_meetings": len(theirs),
        "last": theirs[0].date if theirs else None,
        "first": theirs[-1].date if theirs else None,
        "meetings": [
            {"folder": meeting.folder, "date": meeting.date, "title": meeting.title}
            for meeting in theirs[:MAX_PERSON_MEETINGS]
        ],
        "open_tasks": brief.open_tasks(theirs)[:MAX_PERSON_TASKS],
    }


ACTIONS: dict[str, Callable[[Sources, JsonObject], JsonObject]] = {
    "search_meetings": search_meetings,
    "transcript": transcript,
    "open_tasks": open_tasks,
    "person": person,
}


def call_tool(sources: Sources, params: JsonObject) -> JsonObject:
    name = params.get("name")
    action = ACTIONS.get(name) if isinstance(name, str) else None
    args = params.get("arguments") or {}
    if action is None or not isinstance(args, dict):
        raise InvalidParams("unknown tool or arguments")
    try:
        data, is_error = action(sources, args), False
    except (ValueError, OSError, sqlite3.Error) as e:
        data, is_error = {"error": json_line.error_text(str(e))}, True
    return {"content": [{"type": "text", "text": json.dumps(data, ensure_ascii=False)}], "isError": is_error}


def result_of(sources: Sources, method: object, params: JsonObject) -> JsonObject:
    if method == protocol.Method.INITIALIZE:
        return protocol.initialize(params)
    if method == protocol.Method.PING:
        return {}
    if method == protocol.Method.TOOLS_LIST:
        return {"tools": TOOLS}
    if method == protocol.Method.TOOLS_CALL:
        return call_tool(sources, params)
    raise UnknownMethod(str(method))


def serve(sources: Sources, stdin: BinaryIO, stdout: TextIO) -> None:
    recorder = mcp_activity.Recorder(ACTIONS)
    protocol.serve(stdin, stdout, recorder.wrap(lambda method, params: result_of(sources, method, params)))


def main() -> int:
    serve(Sources(config.index_path(), config.meetings_dir()), sys.stdin.buffer, sys.stdout)
    return 0
