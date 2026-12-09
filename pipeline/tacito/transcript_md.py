from __future__ import annotations

import contextlib
import os
import re

from tacito import config, files, storage, strings, text
from tacito.json_types import JsonObject


def header(meta: JsonObject) -> str:
    start = str(meta.get("start") or "")[:16].replace("T", " ")
    end = (meta.get("end") or "")[11:16]
    minutes = round((meta.get("duration_s") or 0) / 60)
    when = f"{start}{'–' + end if end else ''}"
    lines = [
        f"# {meta.get('title') or strings.t('transcript.meeting')}",
        "",
        strings.t("transcript.date", when=when, minutes=minutes, app=meta.get("app", "?")),
    ]
    optional = (
        ("project", "transcript.project", lambda v: {"project": v}),
        ("participants", "transcript.participants", lambda v: {"names": ", ".join(v)}),
        ("voices", "transcript.voices", lambda v: {"names": ", ".join(v)}),
        ("engine", "transcript.transcription", lambda v: {"engine": v, "language": config.language()}),
        ("warnings", "transcript.warnings", lambda v: {"warnings": "; ".join(v)}),
    )
    lines += [strings.t(key, **fields(meta[name])) for name, key, fields in optional if meta.get(name)]
    return "\n".join(lines) + "\n"


def _existing_summary(folder: str) -> str | None:
    with contextlib.suppress(OSError), open(storage.path(folder, "summary.md"), encoding="utf-8") as f:
        return f.read()
    return None


def _notes_section(folder: str) -> list[str]:
    notes, _ = storage.read_notes(folder)
    if not notes:
        return []
    notes = re.sub(r"^(#{1,4}) ", lambda g: "#" * (len(g.group(1)) + 2) + " ", notes, flags=re.M)
    return [f"## {strings.t('transcript.notes_heading')}", "", notes, ""]


def _screenshots_section(meta: JsonObject) -> list[str]:
    shots = meta.get("auto_screenshots") or []
    if not shots:
        return []
    lines = [f"## {strings.t('transcript.screenshots_heading')}", ""]
    return lines + [f"**[{text.hms(shot['t'])}]** ![{text.hms(shot['t'])}]({shot['file']})\n" for shot in shots]


def write_transcript(folder: str, meta: JsonObject, turn_list: list[JsonObject], *, summary: str | None = None) -> None:
    parts = [header(meta)]
    summary = _existing_summary(folder) if summary is None else summary
    if summary:
        parts += [f"## {strings.t('transcript.summary_heading')}", "", summary.strip(), ""]
    parts += _notes_section(folder) + _screenshots_section(meta)
    parts += [f"## {strings.t('transcript.transcript_heading')}", ""]
    parts += [f"**[{text.hms(t['start'])}] {t['speaker']}:** {t['text']}\n" for t in turn_list]
    files.write_text_atomic(os.path.join(folder, "transcript.md"), "\n".join(parts))


def rewrite_transcript(folder: str, meta: JsonObject) -> None:
    turn_list = storage.read_turns(folder)
    if turn_list is not None:
        write_transcript(folder, meta, turn_list)


def refresh_transcript(folder: str) -> JsonObject:
    with storage.meeting_lock(folder):
        meta = storage.read_meta(folder)
        rewrite_transcript(folder, meta)
    return meta
