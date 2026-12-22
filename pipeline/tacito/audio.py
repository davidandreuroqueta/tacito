from __future__ import annotations

import array
import os
import re
import subprocess
import wave

from tacito import config, legacy, platforms, storage, wav_header

TRACKS = ("me", "others", "room")
_RECOVERED = ".recovered"
_RECOVERED_NAMES = {
    name
    for track in TRACKS
    for ext in ("wav", "m4a")
    for name in (f"{track}{_RECOVERED}.{ext}", legacy.FILE_NAMES[f"{track}{_RECOVERED}.{ext}"])
}
CONVERT_TIMEOUT_S = 3600
CHUNK_TIMEOUT_S = 300
RECORDING_QUIET_S = 120
PROBE_TIMEOUT_S = 60
DIGITAL_SILENCE_DB = -91.0
MIN_M4A_BYTES = 1000
RMS_STRIDE = 4
MIN_MODEL_TIMEOUT_S = 1800
MODEL_SECONDS_PER_AUDIO_SECOND = 4


def ffmpeg() -> str:
    return platforms.tool("ffmpeg")


def _ffprobe() -> str:
    return platforms.tool("ffprobe")


def _to_16k_mono(*, source: list[str], dst: str) -> list[str]:
    return [ffmpeg(), "-y", "-v", "error", *source, "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", dst]


def to_16k(src: str, dst: str) -> None:
    subprocess.run(_to_16k_mono(source=["-i", src], dst=dst), check=True, timeout=CONVERT_TIMEOUT_S)


def mean_volume(path: str) -> float:
    completed = subprocess.run(
        [ffmpeg(), "-v", "info", "-i", path, "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=CONVERT_TIMEOUT_S,
    )
    match = re.search(r"mean_volume:\s*(-?[\d.]+) dB", completed.stderr or "")
    return float(match.group(1)) if match else DIGITAL_SILENCE_DB


def wav_duration(path: str) -> float:
    try:
        with wave.open(path, "rb") as w:
            return w.getnframes() / float(w.getframerate())
    except (wave.Error, OSError, EOFError):
        return 0.0


def model_timeout(wav16: str) -> float:
    return max(MIN_MODEL_TIMEOUT_S, MODEL_SECONDS_PER_AUDIO_SECOND * wav_duration(wav16))


def track_duration(src: str) -> float:
    info = wav_header.wav_in_progress(src)
    if info:
        return info.duration
    completed = subprocess.run(
        [_ffprobe(), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", src],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=PROBE_TIMEOUT_S,
    )
    try:
        return float(completed.stdout.strip())
    except ValueError:
        return 0.0


def _cut_recording_wav(src: str, info: wav_header.WavData, span: tuple[float, float], *, dst: str) -> float:
    first = max(0, int(span[0] * info.sample_rate))
    last = min(info.bytes // info.block, int(span[1] * info.sample_rate))
    if last <= first:
        return 0.0
    with open(src, "rb") as f:
        f.seek(info.start + first * info.block)
        data = f.read((last - first) * info.block)
    raw = ["-f", info.pcm, "-ar", str(info.sample_rate), "-ac", str(info.channels), "-i", "pipe:0"]
    subprocess.run(_to_16k_mono(source=raw, dst=dst), input=data, check=True, timeout=CHUNK_TIMEOUT_S)
    return len(data) / info.block / info.sample_rate


def cut_16k(src: str, span: tuple[float, float], *, dst: str) -> float:
    info = wav_header.wav_in_progress(src)
    if info:
        return _cut_recording_wav(src, info, span, dst=dst)
    start, end = span
    seek = ["-ss", f"{start:.3f}", "-i", src, "-t", f"{end - start:.3f}"]
    subprocess.run(_to_16k_mono(source=seek, dst=dst), check=True, timeout=CHUNK_TIMEOUT_S)
    return wav_duration(dst)


def rms(path16: str, a: float, b: float) -> float:
    with wave.open(path16, "rb") as w:
        sr, n = w.getframerate(), w.getnframes()
        fa, fb = max(0, int(a * sr)), min(n, int(b * sr))
        if fb <= fa:
            return 0.0
        w.setpos(fa)
        samples = array.array("h", w.readframes(fb - fa))
    sampled = samples[::RMS_STRIDE]
    return float((sum(x * x for x in sampled) / max(1, len(sampled))) ** 0.5)


def _compress_track(wav: str) -> str | None:
    m4a = wav[: -len("wav")] + "m4a"
    completed = subprocess.run(
        [ffmpeg(), "-y", "-v", "error", "-i", wav, "-c:a", "aac", "-b:a", config.current()["audio"]["bitrate"], m4a],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=CONVERT_TIMEOUT_S,
    )
    if completed.returncode == 0 and os.path.exists(m4a) and os.path.getsize(m4a) > MIN_M4A_BYTES:
        return m4a
    storage.log(f"could not compress {os.path.basename(wav)} (kept): {(completed.stderr or '')[-200:]}")
    return None


def compress(folder: str) -> list[str]:
    done = []
    for track in TRACKS:
        wav = recorded_file(folder, track, "wav")
        m4a = _compress_track(wav) if wav else None
        if wav and m4a:
            done.append(m4a)
            if not config.current()["audio"]["keep_wav"]:
                os.remove(wav)
    return done


def _first_existing(folder: str, names: list[str]) -> str | None:
    for name in names + [legacy.FILE_NAMES[n] for n in names]:
        path = os.path.join(folder, name)
        if os.path.exists(path):
            return path
    return None


def recorded_file(folder: str, track: str, ext: str) -> str | None:
    return _first_existing(folder, [f"{track}.{ext}"])


def recorded_files(folder: str, ext: str) -> list[str]:
    return [found for track in TRACKS if (found := recorded_file(folder, track, ext))]


def track_source(folder: str, track: str) -> str | None:
    return _first_existing(folder, [f"{track}{mark}.{ext}" for mark in (_RECOVERED, "") for ext in ("wav", "m4a")])


def is_recovered(path: str) -> bool:
    return os.path.basename(path) in _RECOVERED_NAMES
