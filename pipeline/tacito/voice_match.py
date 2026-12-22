from __future__ import annotations

from tacito import config, storage, text, voice_library
from tacito.json_types import JsonObject
from tacito.voices_doc import VoiceSource


def _cosine(u: list[float], v: list[float]) -> float:
    nu = sum(x * x for x in u) ** 0.5
    nv = sum(x * x for x in v) ** 0.5
    return sum(x * y for x, y in zip(u, v, strict=False)) / (nu * nv) if nu and nv else 0.0


def _unit(v: list[float]) -> list[float]:
    n = sum(x * x for x in v) ** 0.5
    return [x / n for x in v] if n else v


def _centroid(embeddings: list[list[float]]) -> list[float]:
    units = [_unit(e) for e in embeddings]
    return [sum(col) / len(units) for col in zip(*units, strict=False)] if units else []


def invitees_from_calendar(participants: list[str]) -> list[str]:
    me = text.normalize_words(config.current()["me"])
    out = []
    for p in participants or []:
        p = " ".join(p.split())
        if p and text.normalize_words(p)[: len(me)] != me:
            out.append(p)
    return out


def _recognize_known(voices: list[JsonObject], library: JsonObject) -> set[str]:
    settings = config.current()["voices"]
    centroids = {n: _centroid([h["embedding"] for h in hs]) for n, hs in library.get("people", {}).items() if hs}
    pairs = [
        (_cosine(v["embedding"], centroid), i, n)
        for i, v in enumerate(voices)
        if v.get("embedding") and not v.get("name") and v["seconds"] >= settings["min_seconds_recognize"]
        for n, centroid in centroids.items()
    ]
    used: set[int] = set()
    named: set[str] = set()
    for similarity, i, n in sorted(pairs, reverse=True):
        if similarity < settings["threshold"] or i in used or n in named:
            continue
        voices[i].update(name=n, source=VoiceSource.KNOWN, similarity=round(similarity, 3))
        used.add(i)
        named.add(n)
    return named


def _recognize_from_calendar(voices: list[JsonObject], participants: list[str], named: set[str]) -> None:
    voices = [v for v in voices if v.get("track") == "others"]
    invitees = invitees_from_calendar(participants)
    total = sum(v["seconds"] for v in voices)
    main = max(voices, key=lambda v: v["seconds"]) if voices else None
    if (
        len(invitees) == 1
        and main
        and not main.get("name")
        and total > 0
        and main["seconds"] >= 0.75 * total
        and text.normalize_name(invitees[0]) not in map(text.normalize_name, named)
    ):
        main.update(name=invitees[0], source=VoiceSource.CALENDAR, similarity=None)


def recognize(voices: list[JsonObject], library: JsonObject, participants: list[str]) -> None:
    named = _recognize_known(voices, library)
    _recognize_from_calendar(voices, participants, named)


def _moved_names(old: list[JsonObject], new_voices: list[JsonObject]) -> dict[str, str]:
    pairs = sorted(
        (
            (_cosine(v["embedding"], n["embedding"]), i, j)
            for i, v in enumerate(old)
            for j, n in enumerate(new_voices)
            if n.get("embedding")
        ),
        reverse=True,
    )
    used_old: set[int] = set()
    used_new: set[int] = set()
    new_id: dict[str, str] = {}
    for similarity, i, j in pairs:
        if similarity < config.current()["voices"]["threshold"] or i in used_old or j in used_new:
            continue
        new_voices[j].update(name=old[i]["name"], source=VoiceSource.MANUAL, similarity=None)
        new_id[old[i]["id"]] = new_voices[j]["id"]
        used_old.add(i)
        used_new.add(j)
    return new_id


def keep_names(previous: list[JsonObject], new_voices: list[JsonObject], meeting: str) -> None:
    old = [v for v in previous if v.get("name") and v.get("source") == VoiceSource.MANUAL and v.get("embedding")]
    if not old:
        return
    new_id = _moved_names(old, new_voices)
    try:
        with voice_library.updating_library() as library:
            voice_library.repoint(library["people"], meeting, new_id)
    except voice_library.DamagedLibraryError as e:
        storage.log(str(e))
