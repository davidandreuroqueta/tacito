from __future__ import annotations

import contextlib
import os
import tempfile
import time
from dataclasses import dataclass, field
from datetime import datetime

from tacito import audio, config, engines, files, heavy, storage, strings, transcript_md, voices
from tacito import transcript_cleanup as cleanup
from tacito.json_types import JsonObject
from tacito.messages import message
from tacito.storage import State

SILENT_TRACK_DB = -70
DIARIZED_TRACKS = ("others", "room")


@dataclass
class _Run:
    engine: engines.EngineFn
    tmp: str
    warnings: list[str]
    segments: dict[str, list[JsonObject]] = field(default_factory=dict)
    wav16: dict[str, str] = field(default_factory=dict)
    description: str = ""


def _engine() -> engines.EngineFn:
    engine = engines.ENGINES.get(config.current()["engine"])
    if not engine:
        raise RuntimeError(f"unknown engine: {config.current()['engine']} (options: {', '.join(engines.ENGINES)})")
    return engine


def _add_once(warnings: list[str], warning: str) -> None:
    if warning not in warnings:
        warnings.append(warning)


def _transcribe_track(run: _Run, name: str, src: str) -> None:
    label = os.path.basename(src).split(".")[0]
    if audio.is_recovered(src):
        _add_once(run.warnings, strings.t("warning.recovered_track", track=label, file=os.path.basename(src)))
    dst = os.path.join(run.tmp, f"{name}16.wav")
    audio.to_16k(src, dst)
    volume = audio.mean_volume(dst)
    if volume < SILENT_TRACK_DB:
        key = "warning.silent_track_system_audio" if name == "others" else "warning.silent_track"
        run.warnings.append(strings.t(key, track=label, db=f"{volume:.0f}"))
        return
    run.wav16[name] = dst
    storage.log(f"transcribing {name} ({audio.wav_duration(dst) / 60:.1f} min, {volume:.0f} dB)...")
    started = time.time()
    run.segments[name], run.description = run.engine(dst, run.tmp)
    storage.log(f"  {len(run.segments[name])} segments in {time.time() - started:.0f} s")


def _diarize(run: _Run) -> dict[str, JsonObject]:
    diarizations: dict[str, JsonObject] = {}
    for name in DIARIZED_TRACKS:
        if not (run.segments.get(name) and name in run.wav16):
            continue
        try:
            started = time.time()
            diarizations[name] = voices.diarize(run.wav16[name], run.tmp)
            count = len({k for _, _, k in diarizations[name]["turns"]})
            storage.log(f"  voices of {name}: {count} in {time.time() - started:.0f} s")
        except (RuntimeError, OSError, ValueError, KeyError) as e:
            storage.log(f"  voices of {name} not separated: {e}")
            run.warnings.append(strings.t("warning.voices_failed", track=name, error=str(e)[:120]))
    return diarizations


def _transcribe_tracks(folder: str, run: _Run) -> dict[str, JsonObject]:
    for name in audio.TRACKS:
        src = audio.track_source(folder, name)
        if src:
            _transcribe_track(run, name, src)
    if not run.segments:
        raise RuntimeError(message("no_speech"))
    me, removed = cleanup.remove_echo(
        run.segments.get("me", []),
        run.segments.get("others", []),
        me16=run.wav16.get("me"),
        others16=run.wav16.get("others"),
    )
    run.segments["me"] = me
    if removed:
        run.warnings.append(strings.t("warning.echo_removed", count=removed))
    return _diarize(run) if config.current()["voices"]["enabled"] else {}


def _speaking_order(segments: dict[str, list[JsonObject]], names: dict[str, str | None]) -> list[JsonObject]:
    defaults = {"me": config.current()["me"], "others": config.current()["others"], "room": config.current()["room"]}
    for track in audio.TRACKS:
        for s in segments.get(track, []):
            s["track"] = track
    for s in segments.get("me", []):
        s["speaker"] = defaults["me"]
    for track in DIARIZED_TRACKS:
        for s in segments.get(track, []):
            s["speaker"] = voices.speaker_of(s, names, defaults[track])
    return sorted((s for track in audio.TRACKS for s in segments.get(track, [])), key=lambda s: s["start"])


def _save_transcript_json(folder: str, merged: list[JsonObject]) -> None:
    rows = [
        {"start": round(t["start"], 2), "end": round(t["end"], 2), "speaker": t["speaker"], "text": t["text"]}
        | ({"track": t["track"]} if t.get("track") else {})
        | ({"voice": t["voice"]} if t.get("voice") else {})
        for t in merged
    ]
    files.write_json_atomic(storage.path(folder, "transcript.json"), rows, indent=1)


def _save_voices(folder: str, meta: JsonObject, found: list[JsonObject]) -> None:
    if found:
        voices.save_voices(folder, found, voices.invitees_from_calendar(meta.get("participants") or []))
        meta["voices"] = voices.voice_names(found)
    elif not config.current()["voices"]["enabled"]:
        meta.pop("voices", None)
        with contextlib.suppress(OSError):
            os.remove(storage.path(folder, "voices.json"))


def _own_warnings_rebuilt(meta: JsonObject) -> list[str]:
    return [a for a in (meta.get("warnings") or []) if not strings.matches("own_warning", a)]


def transcribe(folder: str, meta: JsonObject) -> JsonObject:
    engine = _engine()
    with tempfile.TemporaryDirectory(prefix="tacito-") as tmp, heavy.heavy_slot():
        run = _Run(engine=engine, tmp=tmp, warnings=_own_warnings_rebuilt(meta))
        diarizations = _transcribe_tracks(folder, run)
    participants = meta.get("participants") or []
    found = voices.split_voices(run.segments, diarizations, participants, folder=folder) if diarizations else []
    everything, loop_warnings = cleanup.remove_loops(
        _speaking_order(run.segments, {v["id"]: v.get("name") for v in found})
    )
    for s in everything:
        s["text"] = cleanup.correct(s["text"])
    merged = cleanup.turns(everything)
    changes = {
        "state": State.TRANSCRIBED,
        "engine": run.description,
        "warnings": run.warnings + loop_warnings,
        "turns": len(merged),
        "words": sum(len(t["text"].split()) for t in merged),
        "transcribed_at": datetime.now().isoformat(timespec="seconds"),
    }

    with storage.meeting_lock(folder):
        _save_transcript_json(folder, merged)
        meta = storage.read_meta(folder)
        meta.update(changes)
        meta.pop("error", None)
        meta.pop("retries", None)
        _save_voices(folder, meta, found)
        storage.save_meta(folder, meta)
        transcript_md.write_transcript(folder, meta, merged)
    storage.log(f"transcribed: {len(merged)} turns, {meta['words']} words")
    return meta
