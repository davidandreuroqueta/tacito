from __future__ import annotations

import os
import subprocess
from datetime import datetime

from tacito import (
    after,
    audio,
    config,
    index,
    messages,
    progress,
    storage,
    strings,
    summary,
    transcribe,
    transcript_md,
    video,
)
from tacito.json_types import JsonObject
from tacito.progress import PROCESSED, TRANSCRIBABLE
from tacito.storage import State


class TranscriptionFailed(RuntimeError):
    pass


def process(folder: str, *, force: bool = False) -> JsonObject:
    folder = os.path.abspath(folder)
    meta = progress.start_again(folder) if force else storage.read_meta(folder)
    storage.log(f"processing {os.path.basename(folder)} (state {meta.get('state')})")
    if meta.get("state") not in (*TRANSCRIBABLE, *PROCESSED):
        index.index_one(folder)
        return meta
    was_cut_short, lacks_summary = bool(meta.get("unfinished")), progress.lacks_summary(meta)
    meta = progress.start(folder, meta)
    if meta["state"] in TRANSCRIBABLE or (was_cut_short and audio.recorded_files(folder, "wav")):
        meta = _transcribe_recorded(folder, meta)
    if lacks_summary and config.current()["summary"]["enabled"]:
        meta = _summarize(folder, meta)
    index.index_one(folder)
    _dispatch_plugin_events(folder, meta)
    return progress.finish(folder)


def _close_unfinished_recording(folder: str) -> JsonObject:
    duration = int(max((audio.track_duration(wav) for wav in audio.recorded_files(folder, "wav")), default=0))

    def close(meta: JsonObject) -> None:
        meta["duration_s"] = duration
        meta["warnings"] = [*(meta.get("warnings") or []), strings.t("warning.recording_not_closed")]

    return storage.update_meta(folder, close)


def _transcribe_recorded(folder: str, meta: JsonObject) -> JsonObject:
    try:
        if meta.get("state") == State.RECORDING:
            meta = _close_unfinished_recording(folder)
        if meta.get("state") in TRANSCRIBABLE:
            meta = transcribe.transcribe(folder, meta)
        meta = _screen_frames(folder, meta)
        audio_files = [os.path.basename(x) for x in _compressed_or_recorded(folder)]
        return storage.update_meta(folder, lambda cur: cur.update(audio=audio_files or cur.get("audio", [])))
    except Exception as e:
        error = str(e)[:500]
        progress.transcription_failed(folder, messages.shown(e)[:500])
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
    return audio.compress(folder) or audio.recorded_files(folder, "wav") or audio.recorded_files(folder, "m4a")


def _summarize(folder: str, meta: JsonObject) -> JsonObject:
    error: Exception | None = None
    if meta.get("state") == State.TRANSCRIBED:
        try:
            meta = summary.summarize(folder, meta)
        except (RuntimeError, OSError, subprocess.TimeoutExpired) as e:
            storage.log(f"no summary ({e}); the transcript is fine")
            error = e
    if config.current()["summary"]["structured"]:
        try:
            after.generate_after(folder, meta)
        except after.TranscriptTooShortError as e:
            storage.log(f"no summary.json ({e})")
        except (RuntimeError, OSError, ValueError, subprocess.TimeoutExpired) as e:
            storage.log(f"no summary.json ({e}); the transcript and the summary are fine")
            error = error or e
    return progress.summary_ended(folder, error)


def _dispatch_plugin_events(folder: str, meta: JsonObject) -> None:
    from tacito.plugins import host as plugin_host
    from tacito.plugins import meeting_send

    try:
        if storage.read_meta(folder).get("plugins_processed"):
            return
        plugin_host.meeting_processed(folder, meta)
        stamp = datetime.now().astimezone().isoformat(timespec="seconds")
        storage.update_meta(folder, lambda cur: cur.update(plugins_processed=stamp))
        meeting_send.send_pending(folder)
    except Exception as e:
        storage.log(f"plugins: could not dispatch meeting.processed ({type(e).__name__})")


def pending() -> list[str]:
    out = []
    for folder in storage.meeting_folders():
        try:
            meta = storage.read_meta(folder)
        except (OSError, ValueError):
            continue
        if progress.is_pending(folder, meta):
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
