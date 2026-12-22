from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
from dataclasses import dataclass
from datetime import datetime

from tacito import audio, config, index, process, progress, storage, strings
from tacito.json_types import JsonObject
from tacito.messages import message
from tacito.storage import State

MAX_TITLE_CHARS = 60
MIN_WAV_BYTES = 1000


def clean_title(title: str, maximum: int = MAX_TITLE_CHARS) -> str:
    s = title.strip()
    while any(p.match(s) for p in strings.patterns("reply_prefixes")):
        s = next(p.sub("", s, count=1) for p in strings.patterns("reply_prefixes") if p.match(s)).lstrip()
    s = re.sub(r'[/:\\?%*|"<>\n\r\t]', " ", s)
    cleaned = re.sub(r"-{2,}", "-", "-".join(s.split())).strip("-.·")
    if len(cleaned) > maximum:
        cleaned = cleaned[:maximum].strip("-")
    return cleaned or "Meeting"


def _to_room_wav(file: str, wav: str) -> None:
    completed = subprocess.run(
        [audio.ffmpeg(), "-y", "-v", "error", "-i", file, "-vn", "-ac", "1", "-ar", "48000", "-c:a", "pcm_s16le", wav],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=audio.CONVERT_TIMEOUT_S,
    )
    if completed.returncode != 0 or not os.path.exists(wav) or os.path.getsize(wav) < MIN_WAV_BYTES:
        raise RuntimeError(message("audio_unreadable", detail=(completed.stderr or "")[-300:].strip()))


def free_folder(base: str) -> str:
    folder, n = os.path.join(config.meetings_dir(), base), 2
    while os.path.exists(folder):
        folder, n = os.path.join(config.meetings_dir(), f"{base}-{n}"), n + 1
    return folder


def _new_meeting(file: str, *, title: str, start: str | None) -> tuple[str, datetime, float]:
    os.makedirs(config.meetings_dir(), exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="tacito-import-", dir=config.meetings_dir()) as tmp:
        wav = os.path.join(tmp, "room.wav")
        _to_room_wav(file, wav)
        duration = audio.wav_duration(wav)
        if start:
            began = datetime.fromisoformat(start.replace("Z", "+00:00")).astimezone()
        else:
            began = datetime.fromtimestamp(os.path.getmtime(file) - duration).astimezone()
        began = began.replace(microsecond=0)
        folder = free_folder(f"{began:%Y-%m-%d_%H%M}_{clean_title(title)}")
        os.makedirs(folder)
        shutil.move(wav, os.path.join(folder, "room.wav"))
    return folder, began, duration


def process_imported(folder: str) -> JsonObject:
    try:
        return process.process(folder)
    except process.TranscriptionFailed:
        return progress.count_retry(folder)
    except Exception as e:
        storage.log(f"ERROR: processing {os.path.basename(folder)} failed: {type(e).__name__}: {e}")
        return storage.read_meta(folder)


@dataclass(frozen=True)
class Recording:
    file: str
    title: str
    project: str
    start: str | None = None
    participants: tuple[str, ...] = ()


def import_recording(recording: Recording, *, process_now: bool = False) -> tuple[str, JsonObject]:
    file = os.path.abspath(os.path.expanduser(recording.file))
    if not os.path.isfile(file):
        raise RuntimeError(message("file_not_found", file=file))
    title, project = recording.title, recording.project
    folder, began, duration = _new_meeting(file, title=title, start=recording.start)
    end = datetime.fromtimestamp(began.timestamp() + duration).astimezone().replace(microsecond=0)
    meta = {
        "title": title,
        "title_source": storage.TitleSource.IMPORTED,
        "start": began.isoformat(),
        "end": end.isoformat(),
        "duration_s": int(round(duration)),
        "app": "In person",
        "project": project,
        "project_source": "imported",
        "state": State.RECORDED,
        "participants": [p.strip() for p in recording.participants if p.strip()],
        "audio": ["room.wav"],
        "imported": {"source": file, "at": datetime.now().isoformat(timespec="seconds")},
        "warnings": [],
        "incidents": [],
    }
    storage.save_meta(folder, meta)
    storage.log(f"imported {os.path.basename(file)} -> {folder} ({duration / 60:.1f} min)")
    index.index_one(folder)
    return folder, process_imported(folder) if process_now else meta
