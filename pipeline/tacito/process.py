from __future__ import annotations

import os
import subprocess
import time
from datetime import datetime

from tacito import after, audio, config, index, messages, storage, strings, summary, transcribe, transcript_md, video
from tacito.json_types import JsonObject
from tacito.storage import State

TRANSCRIBABLE = (State.RECORDING, State.RECORDED, State.ERROR)
PROCESSED = (State.TRANSCRIBED, State.SUMMARIZED)
MAX_RETRIES = 3


class TranscriptionFailed(RuntimeError):
    pass


def process(folder: str, *, force: bool = False) -> JsonObject:
    folder = os.path.abspath(folder)
    meta = _reset(folder) if force else storage.read_meta(folder)
    storage.log(f"processing {os.path.basename(folder)} (state {meta.get('state')})")
    if meta.get("state") in TRANSCRIBABLE:
        meta = _transcribe_recorded(folder, meta)
    if meta.get("state") == State.TRANSCRIBED and config.current()["summary"]["enabled"]:
        meta = _summarize(folder, meta)
    index.index_one(folder)
    if meta.get("state") in PROCESSED:
        meta = _dispatch_plugin_events(folder, meta)
    return meta


def count_retry(folder: str) -> JsonObject:
    return storage.update_meta(folder, lambda meta: meta.update(retries=meta.get("retries", 0) + 1))


def _reset(folder: str) -> JsonObject:
    def reset(meta: JsonObject) -> None:
        meta["state"] = State.RECORDED
        meta.pop("plugins_processed", None)

    return storage.update_meta(folder, reset)


def _close_unfinished_recording(folder: str) -> JsonObject:
    duration = int(max((audio.wav_duration(wav) for wav in _recorded_wavs(folder, ("me", "others"))), default=0))

    def close(meta: JsonObject) -> None:
        meta["duration_s"] = duration
        meta["warnings"] = [*(meta.get("warnings") or []), strings.t("warning.recording_not_closed")]

    return storage.update_meta(folder, close)


def _transcribe_recorded(folder: str, meta: JsonObject) -> JsonObject:
    try:
        if meta.get("state") == State.RECORDING:
            meta = _close_unfinished_recording(folder)
        meta = transcribe.transcribe(folder, meta)
        meta = _screen_frames(folder, meta)
        audio_files = [os.path.basename(x) for x in _compressed_or_recorded(folder)]
        return storage.update_meta(folder, lambda cur: cur.update(audio=audio_files or cur.get("audio", [])))
    except Exception as e:
        error = str(e)[:500]
        shown = messages.shown(e)[:500]
        storage.update_meta(folder, lambda cur: cur.update(state=State.ERROR, error=shown))
        storage.log(f"ERROR: {e}")
        index.index_one(folder)
        raise TranscriptionFailed(error or type(e).__name__) from e


def _screen_frames(folder: str, meta: JsonObject) -> JsonObject:
    if not os.path.exists(video.screen_video(folder, meta)):
        return meta
    try:
        video.extract_frames(folder, meta)
        meta = transcript_md.refresh_transcript(folder)
    except (OSError, subprocess.SubprocessError, ValueError) as e:
        storage.log(f"no video captures ({e}); the transcript is fine")
    return meta


def _compressed_or_recorded(folder: str) -> list[str]:
    return audio.compress(folder) or _recorded_wavs(folder) or _recorded_m4as(folder)


def _summarize(folder: str, meta: JsonObject) -> JsonObject:
    try:
        meta = summary.summarize(folder, meta)
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as e:
        storage.log(f"no summary ({e}); the transcript is fine")
    if config.current()["summary"]["structured"]:
        try:
            after.generate_after(folder, meta)
        except (RuntimeError, OSError, ValueError, subprocess.TimeoutExpired) as e:
            storage.log(f"no summary.json ({e}); the transcript and the summary are fine")
    return meta


def _dispatch_plugin_events(folder: str, meta: JsonObject) -> JsonObject:
    from tacito.plugins import host as plugin_host
    from tacito.plugins import meeting_send

    try:
        if storage.read_meta(folder).get("plugins_processed"):
            return meta
        plugin_host.meeting_processed(folder, meta)
        stamp = datetime.now().astimezone().isoformat(timespec="seconds")
        storage.update_meta(folder, lambda cur: cur.update(plugins_processed=stamp))
        meeting_send.send_pending(folder)
        return dict(meta, plugins_processed=stamp)
    except Exception as e:
        storage.log(f"plugins: could not dispatch meeting.processed ({type(e).__name__})")
        return meta


def _recorded_m4as(folder: str) -> list[str]:
    return [m4a for track in audio.TRACKS if (m4a := audio.recorded_file(folder, track, "m4a"))]


def _recorded_wavs(folder: str, tracks: tuple[str, ...] = audio.TRACKS) -> list[str]:
    return [wav for track in tracks if (wav := audio.recorded_file(folder, track, "wav"))]


def _is_pending(folder: str, meta: JsonObject) -> bool:
    if meta.get("state") not in TRANSCRIBABLE:
        return False
    if meta.get("state") == State.ERROR and meta.get("retries", 0) >= MAX_RETRIES:
        return False
    wavs = _recorded_wavs(folder)
    if not wavs and not _recorded_m4as(folder):
        return False
    return all(time.time() - os.path.getmtime(w) >= audio.RECORDING_QUIET_S for w in wavs)


def pending() -> list[str]:
    out = []
    for folder in storage.meeting_folders():
        try:
            meta = storage.read_meta(folder)
        except (OSError, ValueError):
            continue
        if _is_pending(folder, meta):
            out.append(folder)
    return out


def notes_edited(folder: str) -> JsonObject:
    folder = os.path.abspath(folder)
    with storage.meeting_lock(folder):
        meta = storage.read_meta(folder)
        if meta.get("state") in PROCESSED:
            transcript_md.rewrite_transcript(folder, meta)
    index.index_one(folder)
    return meta
