from __future__ import annotations

import os
import shutil
import tempfile
import zipfile
from datetime import datetime
from typing import NamedTuple

from tacito import config, files, index, recording_import, storage, transcript_md
from tacito.json_types import JsonObject
from tacito.messages import message
from tacito.storage import State

EXTENSION = ".tacito"
AUDIO = "room.m4a"
FINISHED = ("sent", "error")
MAX_BYTES = {
    "meta.json": 1 << 20,
    "transcript.json": 50 << 20,
    "notes.md": 5 << 20,
    "notes.json": 10 << 20,
    AUDIO: 4 << 30,
}


class NotAPhoneMeeting(RuntimeError):
    pass


class Imported(NamedTuple):
    folder: str
    meta: JsonObject
    already_imported: bool = False


def is_phone_meeting(file: str) -> bool:
    return file.lower().endswith(EXTENSION)


def _unpack(file: str, folder: str) -> None:
    with zipfile.ZipFile(file) as bundle:
        for entry in bundle.infolist():
            if entry.file_size > MAX_BYTES.get(entry.filename, -1):
                raise RuntimeError(message("phone_unexpected_file", file=entry.filename[:80]))
            with bundle.open(entry) as source, open(os.path.join(folder, entry.filename), "wb") as target:
                shutil.copyfileobj(source, target)


def _text(value: object) -> str:
    return value.strip() if isinstance(value, str) else ""


def _texts(value: object) -> list[str]:
    return [text for item in value if (text := _text(item))] if isinstance(value, list) else []


def _finished_sends(value: object) -> JsonObject:
    sends = value.items() if isinstance(value, dict) else []
    return {str(name): send for name, send in sends if isinstance(send, dict) and send.get("state") in FINISHED}


def _phone_meta(folder: str, file: str) -> JsonObject:
    try:
        sent = storage.read_meta(folder)
        began = datetime.fromisoformat(sent["start"])
        end = datetime.fromisoformat(sent["end"])
        phone_id = _text(sent["phone"]["id"])
        duration = int(sent["duration_s"])
    except (OSError, ValueError, KeyError, TypeError) as e:
        raise NotAPhoneMeeting(message("not_a_phone_meeting", detail=f"{type(e).__name__}: {e}")) from e
    has_audio = os.path.exists(os.path.join(folder, AUDIO))
    if not has_audio and not storage.read_turns(folder):
        raise RuntimeError(message("phone_meeting_empty"))
    typed = sent.get("title_source") == storage.TitleSource.YOU
    return {
        "kind": "meeting",
        "title": _text(sent.get("title")) or "Meeting",
        "title_source": storage.TitleSource.YOU if typed else storage.TitleSource.IMPORTED,
        "start": began.isoformat(),
        "end": end.isoformat(),
        "duration_s": duration,
        "app": "In person",
        "project": _text(sent.get("project")),
        "state": State.RECORDED if has_audio else State.TRANSCRIBED,
        "participants": _texts(sent.get("participants")),
        "audio": [AUDIO] if has_audio else [],
        "warnings": _texts(sent.get("warnings")),
        "incidents": [],
        "sends": _finished_sends(sent.get("sends")),
        "phone": {"id": phone_id, "system": _text(sent["phone"].get("system"))},
        "imported": {"source": file, "at": datetime.now().isoformat(timespec="seconds")},
    }


def _already_imported(phone_id: str) -> str | None:
    for folder in storage.meeting_folders():
        try:
            phone = storage.read_meta(folder).get("phone")
        except (OSError, ValueError):
            continue
        if isinstance(phone, dict) and phone_id and phone.get("id") == phone_id:
            return folder
    return None


def _name_the_room(folder: str) -> None:
    turns = storage.read_turns(folder)
    if turns:
        room = config.current()["room"]
        files.write_json_atomic(
            os.path.join(folder, "transcript.json"), [{**turn, "speaker": room, "track": "room"} for turn in turns]
        )


def _place(unpacked: str, meta: JsonObject) -> str:
    began = datetime.fromisoformat(meta["start"])
    folder = recording_import.free_folder(f"{began:%Y-%m-%d_%H%M}_{recording_import.clean_title(meta['title'])}")
    _name_the_room(unpacked)
    storage.save_meta(unpacked, meta)
    if meta["state"] == State.TRANSCRIBED:
        transcript_md.rewrite_transcript(unpacked, meta)
    os.rename(unpacked, folder)
    return folder


def import_phone_meeting(file: str, *, process_now: bool = False) -> Imported:
    file = os.path.abspath(os.path.expanduser(file))
    os.makedirs(config.meetings_dir(), exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="tacito-import-", dir=config.meetings_dir()) as tmp:
        unpacked = os.path.join(tmp, "meeting")
        os.makedirs(unpacked)
        try:
            _unpack(file, unpacked)
        except zipfile.BadZipFile as e:
            raise NotAPhoneMeeting(message("not_a_phone_meeting", detail=str(e))) from e
        meta = _phone_meta(unpacked, file)
        known = _already_imported(meta["phone"]["id"])
        if known:
            storage.log(f"already imported: {known}")
            return Imported(known, storage.read_meta(known), already_imported=True)
        folder = _place(unpacked, meta)
    storage.log(f"imported {os.path.basename(file)} -> {folder}")
    index.index_one(folder)
    return Imported(folder, recording_import.process_imported(folder) if process_now else meta)
