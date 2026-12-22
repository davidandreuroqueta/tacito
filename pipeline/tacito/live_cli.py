from __future__ import annotations

import contextlib
import json
import os
import signal
import sys
import time
from dataclasses import dataclass
from enum import StrEnum
from types import FrameType
from typing import NoReturn, TextIO

from tacito import json_line, live, live_panel, live_transcribe
from tacito.cli_args import text_or_input
from tacito.json_types import JsonObject


class Action(StrEnum):
    TRANSCRIBE = "transcribe"
    SEGMENTS = "segments"
    CARDS = "cards"


PANEL_MODE = "panel"
QUERY_MODES = (*live.Mode, PANEL_MODE)
LIVE_ACTIONS = {"--transcribe": Action.TRANSCRIBE, "--segments": Action.SEGMENTS, "--cards": Action.CARDS}
LIVE_OPTIONS = {"--mode": "mode", "--question": "question", "--since": "since"}
LIVE_USAGE = (
    "usage: live <folder> --transcribe | --segments [--since SEC] | --cards | "
    '--mode panel|summary|minute|five|questions|free [--question "text" | --question -]'
)


@dataclass(frozen=True)
class LiveArgs:
    folder: str
    action: Action | None
    mode: str | None
    question: str | None
    since: str | None


class _Terminated(BaseException):
    pass


def _raise_terminated(signum: int, frame: FrameType | None) -> NoReturn:
    raise _Terminated


def main_live(args: list[str]) -> int:
    out = sys.stdout
    previous = None
    with contextlib.suppress(ValueError):
        previous = signal.signal(signal.SIGTERM, _raise_terminated)
    try:
        return _run_live_cli(args, out)
    except _Terminated:
        print(json.dumps({"ok": False, "error": "cancelled"}, ensure_ascii=False), file=out)
        return 143
    finally:
        if previous is not None:
            signal.signal(signal.SIGTERM, previous)


def _seconds_since(value: str | None) -> float:
    try:
        seconds = float(value or 0)
    except ValueError:
        raise ValueError(f"--since is not a number: {value}") from None
    if not 0 <= seconds < 1e7:
        raise ValueError(f"--since out of range: {value}")
    return seconds


def _scan(args: list[str]) -> tuple[str | None, Action | None, dict[str, str]]:
    folder: str | None = None
    action: Action | None = None
    options: dict[str, str] = {}
    i = 0
    while i < len(args):
        if args[i] in LIVE_ACTIONS and not action:
            action = LIVE_ACTIONS[args[i]]
        elif args[i] in LIVE_OPTIONS and i + 1 < len(args):
            options[LIVE_OPTIONS[args[i]]] = args[i + 1]
            i += 1
        elif folder is None:
            folder = args[i]
        else:
            raise ValueError(f"extra argument: {args[i]}")
        i += 1
    return folder, action, options


def _live_args(args: list[str]) -> LiveArgs:
    folder, action, options = _scan(args)
    if not folder or not os.path.isdir(folder):
        raise ValueError(f"folder does not exist: {folder}")
    mode, since = options.get("mode"), options.get("since")
    if mode is not None and mode not in QUERY_MODES:
        raise ValueError(f"unknown mode: {mode} (options: {', '.join(QUERY_MODES)})")
    if bool(action) == bool(mode) or (since is not None and action != Action.SEGMENTS):
        raise ValueError(LIVE_USAGE)
    return LiveArgs(os.path.abspath(folder), action, mode, options.get("question"), since)


def _transcribe_live(folder: str) -> JsonObject:
    started = time.time()
    info = live_transcribe.catch_up(folder)
    try:
        mentions = live_panel.record_mentions(folder)
    except OSError as e:
        print(f"mentions not recorded: {e}", file=sys.stderr)
        mentions = []
    return {
        "ok": True,
        "mode": Action.TRANSCRIBE,
        "busy": info.busy,
        "at_s": round(info.end, 1),
        "covered_until": round(info.covered_until, 1),
        "transcribed": round(info.transcribed, 1),
        "seconds": round(time.time() - started, 1),
        "new_mentions": mentions,
    }


def _run_live(parsed: LiveArgs) -> JsonObject:
    meeting_folder = parsed.folder
    if parsed.action == Action.TRANSCRIBE:
        return _transcribe_live(meeting_folder)
    if parsed.action == Action.SEGMENTS:
        return live_panel.segments_since(meeting_folder, _seconds_since(parsed.since))
    if parsed.action == Action.CARDS:
        from tacito.plugins import live as plugin_live

        return plugin_live.live_cards(meeting_folder)
    if parsed.mode == PANEL_MODE:
        return live_panel.update_panel(meeting_folder)
    return live.ask_live(meeting_folder, parsed.mode or "", text_or_input(parsed.question or ""))


def _run_live_cli(args: list[str], out: TextIO) -> int:
    return 0 if json_line.answer(lambda: _run_live(_live_args(args)), out) is not None else 1
