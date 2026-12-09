from __future__ import annotations

import os

from tacito import audio, config, engines, live_store, transcript_cleanup
from tacito.json_types import JsonObject

TRACKS = ("me", "others")


def live_sources(folder: str) -> dict[str, str]:
    return {name: src for name in TRACKS if (src := audio.track_source(folder, name))}


def audio_end(sources: dict[str, str]) -> float:
    durations = [audio.track_duration(s) for s in sources.values()]
    if not durations:
        return 0.0
    return min(durations) if max(durations) - min(durations) <= 30 else max(durations)


def _engine() -> engines.EngineFn:
    name = config.current()["live"].get("engine") or config.current()["engine"]
    engine = engines.ENGINES.get(name)
    if not engine:
        raise RuntimeError(f"unknown engine: {name}")
    return engine


def _audible_cut(src: str, dst: str, *, span: tuple[float, float]) -> bool:
    return audio.cut_16k(src, span, dst=dst) >= 0.5 and audio.mean_volume(dst) >= -70


def _in_chunk(
    track: str, segments: list[JsonObject], *, cut_from: float, span: tuple[float, float]
) -> list[JsonObject]:
    kept, _ = transcript_cleanup.remove_loops(segments)
    out: list[JsonObject] = []
    for x in kept:
        t0, t1 = cut_from + x["start"], cut_from + x["end"]
        if span[0] <= (t0 + t1) / 2 < span[1]:
            text = transcript_cleanup.correct(x["text"])
            out.append({"start": round(t0, 2), "end": round(t1, 2), "speaker": track, "text": text})
    return out


def transcribe_chunk(sources: dict[str, str], span: tuple[float, float], tmp: str) -> list[JsonObject]:
    engine = _engine()
    start, end = span
    cut_from = max(0.0, start - live_store.live_setting("overlap_s"))
    wavs: dict[str, str] = {}
    found: dict[str, list[JsonObject]] = {}
    for track, src in sources.items():
        dst = os.path.join(tmp, f"{track}16-{int(cut_from * 1000)}.wav")
        if _audible_cut(src, dst, span=(cut_from, end)):
            wavs[track] = dst
            found[track] = engine(dst, tmp)[0]
    others = found.get("others", [])
    mine, _ = transcript_cleanup.remove_echo(
        found.get("me", []), others, me16=wavs.get("me"), others16=wavs.get("others")
    )
    out = [
        s
        for track, segments in (("me", mine), ("others", others))
        for s in _in_chunk(track, segments, cut_from=cut_from, span=span)
    ]
    return sorted(out, key=lambda s: s["start"])
