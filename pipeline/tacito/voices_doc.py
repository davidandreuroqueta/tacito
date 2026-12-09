from __future__ import annotations

from enum import StrEnum

from tacito import config, files, storage
from tacito.json_types import JsonObject


class VoiceSource(StrEnum):
    MANUAL = "manual"
    KNOWN = "known"
    CALENDAR = "calendar"


def speaker_of(t: JsonObject, names: dict[str, str | None], default: str) -> str:
    if t.get("voice"):
        voice: str = t["voice"]
        return names.get(voice) or voice
    return default


def read_voices(folder: str) -> JsonObject:
    doc = storage.read_doc(folder, "voices.json", kind="voices", default={"version": 1, "voices": []})
    return doc if isinstance(doc, dict) else {"version": 1, "voices": []}


def save_voices(folder: str, voices: list[JsonObject], invitees: list[str]) -> None:
    files.write_json_atomic(
        storage.path(folder, "voices.json"),
        {"version": 1, "model": config.current()["voices"]["model"], "invitees": invitees, "voices": voices},
        indent=1,
    )


def voice_names(voices: list[JsonObject]) -> list[str]:
    return list(dict.fromkeys(v.get("name") or v["id"] for v in voices))
