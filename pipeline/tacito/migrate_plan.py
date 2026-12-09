from __future__ import annotations

import contextlib
import json
import os
import time
from dataclasses import dataclass, field
from enum import StrEnum

from tacito import audio, legacy
from tacito.migrate_files import Conflict, upgraded_bytes

LIVE_FOLDERS = ("vivo", "live")
MEETING_FILES = {
    "transcript.json": "transcript",
    "voices.json": "voices",
    "notes.json": "notes",
    "summary.json": "summary",
    "brief.json": "brief",
}
LIVE_FILES = {
    "state.json": "live_state",
    "panel.json": "live_panel",
    "segments.jsonl": "live_segment",
    "answers.jsonl": "live_answer",
    "mentions.jsonl": "live_mention",
    "cards.json": "live_cards",
}
LEGACY_INDEX_FILES = tuple(legacy.FILE_NAMES[name] for name in ("index.sqlite", "INDEX.md"))


@dataclass(frozen=True)
class Action:
    meeting: str
    path: str


@dataclass(frozen=True)
class Change:
    action: Action
    original: bytes
    new: bytes


@dataclass
class ScanInfo:
    meetings: int = 0
    migrated: int = 0
    already: int = 0
    skipped: list[dict[str, str]] = field(default_factory=list)
    leftovers: list[str] = field(default_factory=list)

    def skip(self, folder: str, reason: str) -> None:
        self.skipped.append({"folder": folder, "reason": reason})


class MeetingFormat(StrEnum):
    LEGACY = "legacy"
    CURRENT = "current"
    RECORDING = "recording"
    FOREIGN = "foreign"


class Unsafe(Exception):
    pass


def read_bytes(path: str) -> bytes:
    with open(path, "rb") as f:
        return f.read()


def _meta(folder: str) -> object:
    path = os.path.join(folder, "meta.json")
    if os.path.islink(path) or not os.path.isfile(path):
        return None
    try:
        return json.loads(read_bytes(path).decode("utf-8"))
    except (OSError, ValueError):
        return None


def _being_recorded(folder: str) -> bool:
    now = time.time()
    with contextlib.suppress(OSError), os.scandir(folder) as entries:
        return any(
            entry.name.endswith(".wav") and now - entry.stat(follow_symlinks=False).st_mtime < audio.RECORDING_QUIET_S
            for entry in entries
        )
    return False


def classify(folder: str) -> MeetingFormat:
    if os.path.islink(folder) or not os.path.isdir(folder):
        return MeetingFormat.FOREIGN
    meta = _meta(folder)
    version = meta.get("version") if isinstance(meta, dict) else None
    if isinstance(version, bool) or version not in (2, 3):
        return MeetingFormat.FOREIGN
    if version == 3:
        return MeetingFormat.CURRENT
    return MeetingFormat.RECORDING if _being_recorded(folder) else MeetingFormat.LEGACY


def _names(today: str) -> list[str]:
    old = legacy.FILE_NAMES.get(today)
    return [old, today] if old else [today]


def _candidates(folder: str) -> list[tuple[str, str]]:
    found = [(name, kind) for today, kind in MEETING_FILES.items() for name in _names(today)]
    found += [(old, MEETING_FILES[today]) for old, today in legacy.OLDER_FILES.items()]
    for live in LIVE_FOLDERS:
        live_dir = os.path.join(folder, live)
        if os.path.islink(live_dir):
            raise Unsafe(f"symlink {live}")
        if os.path.isdir(live_dir):
            found += [
                (f"{live}/{os.path.basename(name)}", kind)
                for today, kind in LIVE_FILES.items()
                for name in _names(f"live/{today}")
            ]
    found.append(("meta.json", "meta"))
    return [(name, kind) for name, kind in found if os.path.lexists(os.path.join(folder, name))]


def _plan_file(folder: str, rel: str, kind: str) -> tuple[bytes, bytes]:
    path = os.path.join(folder, rel)
    if os.path.islink(path):
        raise Unsafe(f"symlink {rel}")
    if not os.path.isfile(path):
        raise Unsafe(f"not a file {rel}")
    try:
        original = read_bytes(path)
        return original, upgraded_bytes(original, rel, kind)
    except Conflict:
        raise
    except (OSError, ValueError, TypeError, AttributeError, RecursionError):
        raise Unsafe(f"unreadable {rel}") from None


def _plan_meeting(root: str, name: str) -> tuple[list[Change], list[str]]:
    folder = os.path.join(root, name)
    changes: list[Change] = []
    conflicts: list[str] = []
    for rel, kind in _candidates(folder):
        try:
            original, new = _plan_file(folder, rel, kind)
        except Conflict:
            conflicts.append(rel)
            continue
        if new != original:
            source = f"{name}/{rel}"
            changes.append(Change(Action(name, source), original, new))
    return changes, conflicts


def _scan_meeting(root: str, name: str, info: ScanInfo) -> list[Change]:
    folder = os.path.join(root, name)
    if classify(folder) == MeetingFormat.FOREIGN:
        info.skip(name, "not a Tácito v2 meeting")
        return []
    info.meetings += 1
    try:
        changes, conflicts = _plan_meeting(root, name)
    except Unsafe as e:
        info.skip(name, str(e))
        return []
    for rel in conflicts:
        info.skip(name, f"conflict {rel}")
    if changes and _being_recorded(folder):
        info.skip(name, "recording")
        return []
    if changes:
        info.migrated += 1
    else:
        info.already += 1
    return changes


def scan(meetings_dir: str) -> tuple[list[Change], ScanInfo]:
    root = os.path.realpath(meetings_dir)
    info = ScanInfo()
    changes: list[Change] = []
    for name in sorted(os.listdir(root)):
        folder = os.path.join(root, name)
        if os.path.islink(folder):
            info.skip(name, "symlink")
        elif os.path.isdir(folder):
            changes += _scan_meeting(root, name, info)
        elif name in LEGACY_INDEX_FILES:
            info.leftovers.append(name)
    return changes, info
