from __future__ import annotations

import json
import os
import sqlite3
import sys
from argparse import Namespace
from collections.abc import Callable

from tacito import config, index, json_line, process, progress, recording_import, recording_phone, storage, voices
from tacito.cli_args import CommandParser, UsageError, common_flags, glue_values
from tacito.json_types import JsonObject

IMPORT_USAGE = (
    "usage: python -m tacito import <audio_file> --title T --project P [--start ISO8601] "
    '[--participants "a,b"] [--process]\n       python -m tacito import <meeting.tacito> [--process]'
)
IMPORT_OPTIONS = ("--title", "--project", "--start", "--participants")
NOT_A_PHONE_MEETING = "not_a_phone_meeting"


def print_json(value: object) -> None:
    print(json.dumps(value, ensure_ascii=False))


def _meeting_summary(folder: str, meta: JsonObject) -> JsonObject:
    return {"folder": os.path.abspath(folder), "state": meta.get("state"), "title": meta.get("title")}


def _required_rest(args: list[str]) -> list[str]:
    rest = common_flags(args).rest
    if not rest:
        raise UsageError
    return rest


def run_process(args: list[str]) -> int:
    parser = CommandParser("process <folder> [--force]")
    parser.add_argument("folder")
    parser.add_argument("--force", action="store_true")
    parsed, _ = parser.parse_known_args(_required_rest(args))
    folder = os.path.abspath(parsed.folder)
    try:
        meta = process.process(folder, force=parsed.force)
    except Exception as e:
        return _process_failed(folder, e)
    print_json(_meeting_summary(folder, meta))
    return 0


def _process_failed(folder: str, error: Exception) -> int:
    reason = f"{type(error).__name__}: {error}"
    storage.log(f"ERROR: processing {os.path.basename(folder)} failed: {reason}")
    title = None
    if isinstance(error, process.TranscriptionFailed):
        try:
            title = progress.count_retry(folder).get("title")
        except (OSError, ValueError) as e:
            storage.log(f"could not count the retry: {type(e).__name__}: {e}")
    print_json({"folder": folder, "state": storage.State.ERROR, "title": title, "error": json_line.error_text(reason)})
    return 1


def _import_parser() -> CommandParser:
    parser = CommandParser("import")
    parser.add_argument("audio")
    for option in IMPORT_OPTIONS:
        parser.add_argument(option)
    parser.add_argument("--process", action="store_true")
    return parser


def _import_phone_meeting(parsed: Namespace) -> recording_phone.Imported:
    return recording_phone.import_phone_meeting(parsed.audio, process_now=parsed.process)


def _import_recording(parsed: Namespace) -> recording_phone.Imported:
    recording = recording_import.Recording(
        parsed.audio,
        title=parsed.title,
        project=parsed.project,
        start=parsed.start,
        participants=tuple((parsed.participants or "").split(",")),
    )
    return recording_phone.Imported(*recording_import.import_recording(recording, process_now=parsed.process))


def _import_refused(title: str | None, error: Exception) -> JsonObject:
    unknown_file = isinstance(error, recording_phone.NotAPhoneMeeting)
    return {
        "folder": None,
        "state": storage.State.ERROR,
        "title": title,
        "error": json_line.error_text(str(error)),
        "reason": NOT_A_PHONE_MEETING if unknown_file else None,
    }


def run_import(args: list[str]) -> int:
    rest = _required_rest(args)
    try:
        parsed = _import_parser().parse_args(glue_values(rest, IMPORT_OPTIONS))
    except UsageError:
        parsed = None
    from_phone = parsed is not None and recording_phone.is_phone_meeting(parsed.audio)
    if parsed is None or not from_phone and (not parsed.title or parsed.project is None):
        print(IMPORT_USAGE, file=sys.stderr)
        return 2
    try:
        imported = _import_phone_meeting(parsed) if from_phone else _import_recording(parsed)
    except Exception as e:
        storage.log(f"ERROR: {e}")
        print_json(_import_refused(parsed.title, e))
        return 1
    state, title = imported.meta.get("state"), imported.meta.get("title")
    print_json(
        {"folder": imported.folder, "state": state, "title": title, "already_imported": imported.already_imported}
    )
    return 0 if state != storage.State.ERROR else 1


def run_notes(args: list[str]) -> int:
    folder = _required_rest(args)[0]
    print_json(_meeting_summary(folder, process.notes_edited(folder)))
    return 0


def _voice_changes(raw: str) -> dict[str, str]:
    changes = json.loads(raw)
    if not isinstance(changes, dict) or not all(isinstance(v, str) for v in changes.values()):
        raise ValueError('expected {"Speaker 1": "Name", ...}')
    return changes


def run_name_voices(args: list[str]) -> int:
    parser = CommandParser("name-voices <folder> <changes>")
    parser.add_argument("folder")
    parser.add_argument("changes")
    parsed = parser.parse_args(common_flags(args).rest)
    folder = os.path.abspath(parsed.folder)
    try:
        meta = voices.name_voices(parsed.folder, _voice_changes(parsed.changes))
    except (RuntimeError, ValueError, OSError, sqlite3.Error) as e:
        print_json({"folder": folder, "state": storage.State.ERROR, "error": json_line.error_text(str(e))})
        return 1
    print_json({"folder": folder, "state": meta.get("state"), "voices": meta.get("voices")})
    return 0


def run_pending(args: list[str]) -> int:
    pending = process.pending()
    print(json.dumps(pending, ensure_ascii=False) if common_flags(args).as_json else "\n".join(pending) or "(none)")
    return 0


def run_index(args: list[str]) -> int:
    parser = CommandParser("index [folder]")
    parser.add_argument("folder", nargs="?")
    folder = parser.parse_args(args).folder
    indexed = int(index.index_one(os.path.abspath(folder))) if folder else index.index_all()
    print(f"{indexed} meetings indexed in {config.index_path()}")
    return 0


def _search_or_list(args: list[str], find: Callable[[list[str], int], list[JsonObject]]) -> int:
    flags = common_flags(args)
    rows = find(flags.rest, flags.limit)
    if flags.as_json:
        print_json(rows)
        return 0
    for x in rows:
        print(f"{x['date']}  {x['title']}  ({x['app']}, {x['duration_min']} min)")
        if x.get("snippet"):
            print(f"    {x['snippet']}")
        print(f"    {x['folder']}")
    return 0


def run_search(args: list[str]) -> int:
    return _search_or_list(args, lambda rest, limit: index.search(" ".join(rest), limit))


def run_list(args: list[str]) -> int:
    return _search_or_list(args, lambda rest, limit: index.list_recent(limit))
