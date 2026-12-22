from __future__ import annotations

import contextlib
import json
import os
import sys
from collections.abc import Callable, Iterator
from datetime import datetime
from enum import StrEnum

from tacito import config, files, legacy
from tacito.json_types import JsonObject

META_VERSION = 3


class State(StrEnum):
    RECORDING = "recording"
    RECORDED = "recorded"
    TRANSCRIBED = "transcribed"
    SUMMARIZED = "summarized"
    ERROR = "error"
    NOTES = "notes"


class TitleSource(StrEnum):
    YOU = "you"
    CALENDAR = "calendar"
    SUMMARY = "summary"
    IMPORTED = "imported"


def log(*a: object) -> None:
    print(f"[{datetime.now():%H:%M:%S}]", *a, file=sys.stderr, flush=True)


def read_json(path: str, default: object) -> object:
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def path(folder: str, name: str) -> str:
    found, walked = folder, ""
    for part in name.split("/"):
        walked = f"{walked}/{part}".lstrip("/")
        current = os.path.join(found, part)
        old = os.path.join(found, os.path.basename(legacy.FILE_NAMES.get(walked, part)))
        found = old if not os.path.exists(current) and os.path.exists(old) else current
    return found


def read_meta(folder: str) -> JsonObject:
    with open(os.path.join(folder, "meta.json"), encoding="utf-8") as f:
        meta = json.load(f)
    if not isinstance(meta, dict):
        raise ValueError("meta.json is not an object")
    upgraded: JsonObject = legacy.upgrade("meta", meta)
    return upgraded


def save_meta(folder: str, meta: JsonObject) -> None:
    files.write_json_atomic(
        os.path.join(folder, "meta.json"), {**meta, "version": META_VERSION}, indent=2, sort_keys=True
    )


@contextlib.contextmanager
def meeting_lock(folder: str) -> Iterator[None]:
    with files.file_lock(os.path.join(folder, ".meeting.lock")):
        yield


def update_meta(folder: str, change: Callable[[JsonObject], None]) -> JsonObject:
    with meeting_lock(folder):
        meta = read_meta(folder)
        change(meta)
        save_meta(folder, meta)
    return meta


def read_doc(folder: str, name: str, *, kind: str, default: object) -> object:
    return legacy.upgrade(kind, read_json(path(folder, name), default))


def _is_turn(turn: object) -> bool:
    if not isinstance(turn, dict):
        return False
    times = (turn.get("start"), turn.get("end"))
    return all(isinstance(t, (int, float)) and not isinstance(t, bool) for t in times) and all(
        isinstance(turn.get(key), str) for key in ("speaker", "text")
    )


def read_turns(folder: str) -> list[JsonObject] | None:
    turns = read_doc(folder, "transcript.json", kind="transcript", default=None)
    if not isinstance(turns, list):
        return None
    return [turn for turn in turns if _is_turn(turn)]


def read_notes(folder: str) -> tuple[str, list[JsonObject]]:
    md = ""
    with contextlib.suppress(OSError), open(path(folder, "notes.md"), encoding="utf-8") as f:
        md = f.read().strip()
    doc = read_doc(folder, "notes.json", kind="notes", default={})
    found = doc.get("paragraphs", []) if isinstance(doc, dict) else []
    return md, [p for p in found if isinstance(p, dict) and "t" in p]


def meeting_folders() -> list[str]:
    root = config.meetings_dir()
    if not os.path.isdir(root):
        return []
    return sorted(os.path.join(root, x) for x in os.listdir(root) if os.path.isfile(os.path.join(root, x, "meta.json")))
