from __future__ import annotations

import os
import re
import subprocess
from dataclasses import dataclass
from enum import StrEnum

from tacito import audio, heavy, storage, text
from tacito.json_types import JsonObject

FRAME_TIMEOUT_S = 120
SCENE_TIMEOUT_S = 3600
SCENE_THRESHOLD = 0.3
NOTE_MIN_GAP_S = 2
FEW_FRAMES = 3


class FrameReason(StrEnum):
    NOTE = "note"
    SCENE = "scene"
    PERIODIC = "periodic"


@dataclass(frozen=True)
class FramePolicy:
    spacing: float = 20.0
    maximum: int = 40
    every: float = 300.0


DEFAULT_POLICY = FramePolicy()
Instant = tuple[float, FrameReason]


def choose_instants(
    notes: list[float], scenes: list[float], *, duration: float, policy: FramePolicy = DEFAULT_POLICY
) -> list[Instant]:
    chosen: list[Instant] = []

    def far_from_chosen(t: float, gap: float) -> bool:
        return 0 <= t <= duration and all(abs(t - x) >= gap for x, _ in chosen)

    for times, reason, gap in ((notes, FrameReason.NOTE, NOTE_MIN_GAP_S), (scenes, FrameReason.SCENE, policy.spacing)):
        for t in sorted(times):
            if far_from_chosen(t, gap):
                chosen.append((t, reason))
    if len(chosen) < FEW_FRAMES:
        t = min(policy.every, duration) / 2
        while t < duration:
            if far_from_chosen(t, policy.spacing):
                chosen.append((t, FrameReason.PERIODIC))
            t += policy.every
    notes_first = sorted(chosen, key=lambda x: (x[1] != FrameReason.NOTE, x[0]))[: policy.maximum]
    return sorted(notes_first)


def video_duration(video: str) -> float:
    completed = subprocess.run(
        [audio.ffmpeg(), "-hide_banner", "-i", video],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=audio.PROBE_TIMEOUT_S,
    )
    match = re.search(r"Duration:\s*(\d+):(\d+):([\d.]+)", completed.stderr or "")
    return int(match.group(1)) * 3600 + int(match.group(2)) * 60 + float(match.group(3)) if match else 0.0


def scene_changes(video: str, threshold: float = SCENE_THRESHOLD) -> list[float]:
    scale = f"scale=320:-2,select='gt(scene,{threshold})',showinfo"
    completed = subprocess.run(
        [audio.ffmpeg(), "-hide_banner", "-nostats", "-i", video, "-an", "-vf", scale, "-f", "null", "-"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=SCENE_TIMEOUT_S,
    )
    return [float(x) for x in re.findall(r"pts_time:([\d.]+)", completed.stderr or "")]


def screen_video(folder: str, meta: JsonObject) -> str:
    file = (meta.get("screen") or {}).get("file")
    return os.path.join(folder, file) if file else storage.path(folder, "screen.mp4")


def _frame(video: str, t: float, target: str) -> bool:
    subprocess.run(
        [audio.ffmpeg(), "-y", "-v", "error", "-ss", f"{t:.2f}", "-i", video, "-frames:v", "1"]
        + ["-vf", "scale='min(1280,iw)':-2", "-q:v", "4", target],
        capture_output=True,
        timeout=FRAME_TIMEOUT_S,
    )
    return os.path.exists(target) and os.path.getsize(target) > 0


def _take_frames(folder: str, video: str, offset: float) -> list[JsonObject]:
    duration = video_duration(video)
    if duration <= 0:
        raise ValueError("cannot read the video duration")
    _, paragraphs = storage.read_notes(folder)
    notes = [float(x["t"]) - offset for x in paragraphs]
    screenshots = storage.path(folder, "screenshots")
    out = os.path.join(screenshots, "auto")
    os.makedirs(out, exist_ok=True)
    taken = []
    for t, reason in choose_instants(notes, scene_changes(video), duration=duration):
        name = text.hms(t + offset).replace(":", "-") + ".jpg"
        if _frame(video, t, os.path.join(out, name)):
            taken.append(
                {"t": round(t + offset, 1), "file": f"{os.path.basename(screenshots)}/auto/{name}", "reason": reason}
            )
    return taken


def extract_frames(folder: str, meta: JsonObject) -> JsonObject:
    offset = float((meta.get("screen") or {}).get("offset_s") or 0)
    with heavy.heavy_slot("frames"):
        taken = _take_frames(folder, screen_video(folder, meta), offset)
    meta = storage.update_meta(folder, lambda current: current.update(auto_screenshots=taken))
    notes = sum(1 for h in taken if h["reason"] == FrameReason.NOTE)
    storage.log(f"video frames: {len(taken)} ({notes} from notes)")
    return meta
