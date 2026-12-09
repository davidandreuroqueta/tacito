from __future__ import annotations

import contextlib
import json
import os
import re

from tacito import config, files, legacy, storage, transcript_md, voice_library
from tacito.json_types import JsonObject
from tacito.voice_match import invitees_from_calendar
from tacito.voices_doc import VoiceSource, read_voices, save_voices, speaker_of, voice_names


def rename_speakers(text: str, renames: dict[str, str]) -> str:
    for old, new in renames.items():
        if new != old:
            text = re.sub(rf"(?<!\w){re.escape(old)}(?![\w])", new.replace("\\", r"\\"), text)
    return text


def _learn_names(by_id: dict[str, JsonObject], changes: dict[str, str], meeting: str) -> None:
    min_seconds = config.current()["voices"]["min_seconds_learn"]
    with voice_library.updating_library() as library:
        people = library.setdefault("people", {})
        for voice_id, name in changes.items():
            voice = by_id[voice_id]
            clean = " ".join((name or "").split()) or None
            voice.update(name=clean, source=VoiceSource.MANUAL if clean else None, similarity=None)
            voice_library.forget(people, meeting, voice_id)
            if clean and voice.get("embedding") and voice.get("seconds", 0) >= min_seconds:
                sample = {
                    "embedding": voice["embedding"],
                    "meeting": meeting,
                    "voice": voice_id,
                    "seconds": voice["seconds"],
                }
                voice_library.learn(people, clean, sample)


def _rename_in_transcript(folder: str, names: dict[str, str | None]) -> None:
    transcript_path = storage.path(folder, "transcript.json")
    if not os.path.exists(transcript_path):
        return
    with open(transcript_path, encoding="utf-8") as f:
        turns = legacy.upgrade("transcript", json.load(f))
    for t in turns:
        if t.get("voice"):
            t["speaker"] = speaker_of(t, names, config.current()["others"])
    files.write_json_atomic(transcript_path, turns, indent=1)


def _rename_in_summary(folder: str, renames: dict[str, str]) -> None:
    summary_path = storage.path(folder, "summary.md")
    with contextlib.suppress(OSError):
        with open(summary_path, encoding="utf-8") as f:
            summary = f.read()
        renamed = rename_speakers(summary, renames)
        if renamed != summary:
            files.write_text_atomic(summary_path, renamed)


def name_voices_locked(folder: str, changes: dict[str, str]) -> JsonObject:
    meta = storage.read_meta(folder)
    stored = read_voices(folder)
    voices: list[JsonObject] = stored.get("voices") or []
    by_id = {v["id"]: v for v in voices}
    unknown = [k for k in changes if k not in by_id]
    if unknown:
        raise RuntimeError(f"voices not in this meeting: {', '.join(unknown)}")
    before = {vid: by_id[vid].get("name") or vid for vid in changes}
    _learn_names(by_id, changes, os.path.basename(folder))
    save_voices(folder, voices, stored.get("invitees") or invitees_from_calendar(meta.get("participants") or []))
    names: dict[str, str | None] = {v["id"]: v.get("name") for v in voices}
    _rename_in_transcript(folder, names)
    _rename_in_summary(folder, {old: names.get(vid) or vid for vid, old in before.items()})
    meta["voices"] = voice_names(voices)
    storage.save_meta(folder, meta)
    transcript_md.rewrite_transcript(folder, meta)
    return meta
