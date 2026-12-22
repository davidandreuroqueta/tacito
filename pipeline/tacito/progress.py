from __future__ import annotations

import os
import time
from enum import StrEnum

from tacito import audio, config, json_line, messages, storage
from tacito.json_types import JsonObject
from tacito.storage import State

TRANSCRIBABLE = (State.RECORDING, State.RECORDED, State.ERROR)
PROCESSED = (State.TRANSCRIBED, State.SUMMARIZED)
MAX_RETRIES = 3


class Left(StrEnum):
    SUMMARY = "summary"
    DELIVERY = "delivery"


def lacks_summary(meta: JsonObject) -> bool:
    if meta.get("state") != State.SUMMARIZED:
        return True
    return meta.get("unfinished") == Left.SUMMARY or bool(meta.get("summary_error"))


def start(folder: str, meta: JsonObject) -> JsonObject:
    left = Left.SUMMARY if lacks_summary(meta) else Left.DELIVERY
    return storage.update_meta(folder, lambda cur: cur.update(unfinished=left))


def _has_audio(folder: str) -> bool:
    return bool(audio.recorded_files(folder, "wav") or audio.recorded_files(folder, "m4a"))


def _is_quiet(folder: str) -> bool:
    wavs = audio.recorded_files(folder, "wav")
    return all(time.time() - os.path.getmtime(wav) >= audio.RECORDING_QUIET_S for wav in wavs)


def start_again(folder: str) -> JsonObject:
    def forget(meta: JsonObject) -> None:
        if _has_audio(folder):
            meta["state"] = State.RECORDED
        elif storage.read_turns(folder) is not None:
            meta["state"] = State.TRANSCRIBED
        for key in ("plugins_processed", "retries", "summary_error", "unfinished"):
            meta.pop(key, None)

    return storage.update_meta(folder, forget)


def transcription_failed(folder: str, error: str) -> None:
    def record(meta: JsonObject) -> None:
        meta.update(state=State.ERROR, error=error)
        meta.pop("unfinished", None)

    storage.update_meta(folder, record)


def count_retry(folder: str) -> JsonObject:
    return storage.update_meta(folder, lambda meta: meta.update(retries=meta.get("retries", 0) + 1))


def summary_ended(folder: str, error: Exception | None) -> JsonObject:
    def record(meta: JsonObject) -> None:
        meta["unfinished"] = Left.DELIVERY
        if error is not None:
            reason = json_line.error_text(messages.shown(error) or type(error).__name__)
            meta.update(summary_error=reason, retries=meta.get("retries", 0) + 1)
        elif meta.pop("summary_error", None):
            meta.pop("plugins_processed", None)

    return storage.update_meta(folder, record)


def finish(folder: str) -> JsonObject:
    def record(meta: JsonObject) -> None:
        meta.pop("unfinished", None)
        if not config.current()["summary"]["enabled"]:
            meta.pop("summary_error", None)
        if "summary_error" not in meta:
            meta.pop("retries", None)

    return storage.update_meta(folder, record)


def is_pending(folder: str, meta: JsonObject) -> bool:
    state = meta.get("state")
    if state != State.RECORDING and meta.get("retries", 0) >= MAX_RETRIES:
        return False
    if state in PROCESSED:
        return bool(meta.get("unfinished") or meta.get("summary_error"))
    if state not in TRANSCRIBABLE or not _has_audio(folder):
        return False
    return state != State.RECORDING or _is_quiet(folder)
