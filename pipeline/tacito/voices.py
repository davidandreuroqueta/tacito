from __future__ import annotations

import os
from dataclasses import dataclass

from tacito import audio, config, storage, strings, uvscript
from tacito.json_types import JsonObject
from tacito.voice_library import library_path as library_path
from tacito.voice_library import read_library as read_library
from tacito.voice_library import save_library as save_library
from tacito.voice_match import invitees_from_calendar as invitees_from_calendar
from tacito.voice_match import keep_names, recognize
from tacito.voice_naming import name_voices_locked
from tacito.voice_naming import rename_speakers as rename_speakers
from tacito.voices_doc import read_voices
from tacito.voices_doc import save_voices as save_voices
from tacito.voices_doc import speaker_of as speaker_of
from tacito.voices_doc import voice_names as voice_names

_PYANNOTE_SCRIPT = r"""
import json, os, sys, warnings
os.environ.setdefault("HF_HUB_OFFLINE", "1")
warnings.filterwarnings("ignore")
import torch
from pyannote.audio import Pipeline
p = Pipeline.from_pretrained(sys.argv[3])
accelerators = {"mps": torch.backends.mps.is_available, "cuda": torch.cuda.is_available}
if sys.argv[4] in accelerators and accelerators[sys.argv[4]]():
    p.to(torch.device(sys.argv[4]))
out = p(sys.argv[1])
full = getattr(out, "speaker_diarization", out)
d = getattr(out, "exclusive_speaker_diarization", None) or full
turns = [[round(s.start, 2), round(s.end, 2), k] for s, _, k in d.itertracks(yield_label=True)]
embeddings = {}
emb = getattr(out, "speaker_embeddings", None)
if emb is not None:
    for i, k in enumerate(full.labels()):
        v = [float(x) for x in emb[i]] if i < len(emb) else []
        if v and all(x == x for x in v):
            embeddings[k] = [round(x, 5) for x in v]
json.dump({"turns": turns, "embeddings": embeddings}, open(sys.argv[2], "w"))
"""


def is_placeholder(name: str) -> bool:
    return strings.matches("speaker_placeholder", name)


def diarize(wav16: str, tmp: str) -> JsonObject:
    settings = config.current()["voices"]
    script = uvscript.Script(settings["package"], _PYANNOTE_SCRIPT, timeout=audio.model_timeout(wav16))
    return uvscript.run_dict(script, args=[wav16, settings["model"], settings["device"]], tmp=tmp)


Turn = tuple[float, float, str]


def label_of(s: JsonObject, turns: list[Turn]) -> str | None:
    share: dict[str, float] = {}
    for start, end, label in turns:
        overlap = min(end, s["end"]) - max(start, s["start"])
        if overlap > 0:
            share[label] = share.get(label, 0.0) + overlap
    if share:
        return max(share, key=lambda k: share[k])
    near = [(max(start - s["end"], s["start"] - end), label) for start, end, label in turns]
    near = [x for x in near if x[0] < 1.0]
    return min(near)[1] if near else None


@dataclass(frozen=True)
class DiarizedTrack:
    track: str
    turns: list[Turn]
    seconds: dict[str, float]
    longest: dict[str, tuple[float, float]]
    embeddings: JsonObject


def _diarized_track(track: str, diarization: JsonObject) -> DiarizedTrack:
    seconds: dict[str, float] = {}
    longest: dict[str, tuple[float, float]] = {}
    for start, end, label in diarization.get("turns") or []:
        seconds[label] = seconds.get(label, 0.0) + (end - start)
        if label not in longest or end - start > longest[label][1] - longest[label][0]:
            longest[label] = (start, end)
    return DiarizedTrack(track, diarization.get("turns") or [], seconds, longest, diarization.get("embeddings") or {})


def _new_voice(diarized: DiarizedTrack, label: str, number: int) -> JsonObject:
    start, end = diarized.longest[label]
    sample_start = min(start + 0.3, end)
    return {
        "id": strings.t("speaker.placeholder", n=number),
        "track": diarized.track,
        "label": label,
        "name": None,
        "source": None,
        "similarity": None,
        "seconds": round(diarized.seconds[label], 1),
        "sample": [round(sample_start, 2), round(min(end, sample_start + 6.0), 2)],
        "embedding": diarized.embeddings.get(label),
    }


def _mark_track(voices: dict[tuple[str, str], JsonObject], segments: list[JsonObject], diarized: DiarizedTrack) -> None:
    for s in sorted(segments, key=lambda x: x["start"]):
        label = label_of(s, diarized.turns)
        if label is None:
            continue
        key = (diarized.track, label)
        if key not in voices:
            voices[key] = _new_voice(diarized, label, len(voices) + 1)
        s["voice"] = voices[key]["id"]


def split_voices(
    tracks: dict[str, list[JsonObject]],
    diarizations: dict[str, JsonObject],
    participants: list[str],
    *,
    folder: str | None = None,
) -> list[JsonObject]:
    voices: dict[tuple[str, str], JsonObject] = {}
    for track, diarization in diarizations.items():
        _mark_track(voices, tracks.get(track, []), _diarized_track(track, diarization))
    result = list(voices.values())
    if folder:
        keep_names(read_voices(folder).get("voices") or [], result, os.path.basename(os.path.abspath(folder)))
    recognize(result, read_library(), participants)
    return result


def name_voices(folder: str, changes: dict[str, str]) -> JsonObject:
    from tacito import index

    folder = os.path.abspath(folder)
    with storage.meeting_lock(folder):
        meta = name_voices_locked(folder, changes)
    index.index_one(folder)
    storage.log(f"voices named in {os.path.basename(folder)}: {', '.join(f'{k}={v}' for k, v in changes.items())}")
    return meta
