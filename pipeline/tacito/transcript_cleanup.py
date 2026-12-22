from __future__ import annotations

import difflib
import itertools
import re
import wave

from tacito import audio, config, strings, text
from tacito.json_types import JsonObject

ECHO_WINDOW_S = 1.5
ECHO_SHARED_WORDS = 0.6
ECHO_SIMILARITY = 0.7
ECHO_MIN_LOUDNESS_RATIO = 0.3
LOOP_MIN_CHARS = 8
LOOP_WARNING_AT = 3
TURN_MAX_PAUSE_S = 2.0
TURN_MAX_CHARS = 1500


def _sounds_like(mine_text: str, near: list[JsonObject]) -> bool:
    mine = text.normalize_words(mine_text)
    theirs_words = text.normalize_words(" ".join(o["text"] for o in near))
    shared = sum(1 for p in mine if p in set(theirs_words)) / max(1, len(mine))
    similar = difflib.SequenceMatcher(None, " ".join(mine), " ".join(theirs_words)).ratio()
    return shared >= ECHO_SHARED_WORDS or similar >= ECHO_SIMILARITY


def _others_louder(s: JsonObject, me16: str | None, others16: str | None) -> bool:
    if not me16 or not others16:
        return True
    try:
        return audio.rms(others16, s["start"], s["end"]) >= ECHO_MIN_LOUDNESS_RATIO * audio.rms(
            me16, s["start"], s["end"]
        )
    except (OSError, EOFError, ValueError, wave.Error):
        return True


def remove_echo(
    me: list[JsonObject], others: list[JsonObject], *, me16: str | None, others16: str | None
) -> tuple[list[JsonObject], int]:
    kept = []
    for s in me:
        near = [o for o in others if o["end"] >= s["start"] - ECHO_WINDOW_S and o["start"] <= s["end"] + ECHO_WINDOW_S]
        if not (near and _sounds_like(s["text"], near) and _others_louder(s, me16, others16)):
            kept.append(s)
    return kept, len(me) - len(kept)


def _source(s: JsonObject) -> tuple[object, object]:
    return s.get("track"), s.get("voice")


def _repeated(out: list[JsonObject], s: JsonObject) -> JsonObject | None:
    words = text.normalize_words(s["text"])
    if len(s["text"]) <= LOOP_MIN_CHARS:
        return None
    same_words = itertools.takewhile(lambda previous: text.normalize_words(previous["text"]) == words, reversed(out))
    return next((previous for previous in same_words if _source(previous) == _source(s)), None)


def remove_loops(segs: list[JsonObject]) -> tuple[list[JsonObject], list[str]]:
    out: list[JsonObject] = []
    warnings: list[str] = []
    repeats = 0
    for s in segs:
        repeated = _repeated(out, s)
        if repeated is not None:
            repeats += 1
            repeated["end"] = s["end"]
            if repeats == LOOP_WARNING_AT:
                warnings.append(strings.t("warning.loop_removed", text=s["text"][:60]))
            continue
        repeats = 0
        out.append(s)
    return out, warnings


def correct(t: str) -> str:
    for pattern, replacement in config.current()["corrections"].items():
        t = re.sub(pattern, replacement, t, flags=re.IGNORECASE)
    return t


def _continues(last: JsonObject, s: JsonObject) -> bool:
    return (
        last["speaker"] == s["speaker"]
        and last.get("voice") == s.get("voice")
        and s["start"] - last["end"] < TURN_MAX_PAUSE_S
        and len(last["text"]) < TURN_MAX_CHARS
    )


def turns(segs: list[JsonObject]) -> list[JsonObject]:
    out: list[JsonObject] = []
    for s in sorted(segs, key=lambda x: x["start"]):
        if out and _continues(out[-1], s):
            out[-1]["end"] = max(out[-1]["end"], s["end"])
            out[-1]["text"] += " " + s["text"]
        else:
            out.append(dict(s))
    return out
