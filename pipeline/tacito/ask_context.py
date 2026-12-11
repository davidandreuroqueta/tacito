from __future__ import annotations

import contextlib
from dataclasses import dataclass

from tacito import after, brief, storage, text
from tacito.index_values import as_texts, shown_date
from tacito.json_types import JsonObject

MAX_CONTEXT = 60_000
MAX_OPEN_TASKS = 60
MAX_NOTES_SHARE = 0.3
MAX_READ = 2_000_000


@dataclass(frozen=True)
class Source:
    folder: str
    title: str
    date: str
    participants: tuple[str, ...]

    def as_json(self) -> JsonObject:
        return {"folder": self.folder, "title": self.title, "date": self.date}


def source_from_row(row: JsonObject) -> Source:
    return Source(str(row["folder"]), str(row["title"] or ""), str(row["date"] or ""), tuple(row["participants"]))


def source_from_meta(folder: str) -> Source:
    meta = storage.read_meta(folder)
    title = meta.get("title")
    return Source(
        folder,
        title if isinstance(title, str) else "",
        shown_date(meta.get("start")),
        tuple(as_texts(meta.get("participants"))),
    )


def _read(folder: str, name: str) -> str:
    with contextlib.suppress(OSError), open(storage.path(folder, name), encoding="utf-8", errors="replace") as f:
        return f.read(MAX_READ).strip()
    return ""


def _task_line(task: JsonObject) -> str:
    mark = "x" if task.get("done") else " "
    owner = task.get("owner") or "no owner"
    due = f" · due {task['due']}" if task.get("due") else ""
    return f"- [{mark}] {task.get('text', '')} · {owner}{due}"


def _items(value: object) -> list[JsonObject]:
    return [item for item in value if isinstance(item, dict)] if isinstance(value, list) else []


def summary_text(folder: str) -> str:
    summary = after.read_summary(folder)
    lines: list[str] = []
    for section in _items(summary.get("sections")):
        lines.append(f"{section.get('title', '')}:")
        lines += [f"- {p['text']}" for p in _items(section.get("points")) if isinstance(p.get("text"), str)]
    tasks = [t for t in _items(summary.get("tasks")) if isinstance(t.get("text"), str)]
    if tasks:
        lines += ["Tasks:", *map(_task_line, tasks)]
    return "\n".join(lines) if lines else _read(folder, "summary.md")


def transcript_text(folder: str) -> str:
    turns = storage.read_turns(folder)
    if turns:
        return "\n".join(f"{turn['speaker']}: {turn['text']}" for turn in turns)
    return _read(folder, "transcript.md")


def _clip(content: str, limit: int) -> str:
    if limit <= 0:
        return ""
    if len(content) <= limit:
        return content
    head = limit * 2 // 5
    tail = limit - head
    return content[:head].rstrip() + "\n[... truncated ...]\n" + content[-tail:].lstrip()


def meeting_block(source: Source, budget: int) -> str:
    header = f"### {source.title} · {source.date} · {', '.join(source.participants[:12]) or 'no participants'}"
    summary = summary_text(source.folder)
    notes = text.notes_for_model(storage.read_notes(source.folder)[0])
    parts = [header, f"Folder: {source.folder}", "", "SUMMARY:", _clip(summary, budget // 3) or "(none)"]
    if notes:
        parts += ["", "USER NOTES:", _clip(notes, int(budget * MAX_NOTES_SHARE))]
    used = sum(len(p) + 1 for p in parts)
    transcript = _clip(transcript_text(source.folder), budget - used - 20)
    parts += ["", "TRANSCRIPT:", transcript or "(none)"]
    return "\n".join(parts)


def budgets(count: int, total: int = MAX_CONTEXT) -> list[int]:
    return [total // count] * count if count > 0 else []


def open_task_lines(index: str, folders: set[str] | None) -> list[str]:
    tasks = brief.open_tasks(brief.indexed_meetings(index))
    chosen = [t for t in tasks if folders is None or t["folder"] in folders][:MAX_OPEN_TASKS]
    return [f'- {t["text"]} · {t["owner"] or "no owner"} · from "{t["title"]}" ({t["date"]})' for t in chosen]


def context_text(sources: list[Source], task_lines: list[str]) -> str:
    blocks = [meeting_block(s, b) for s, b in zip(sources, budgets(len(sources)), strict=True)]
    parts = ["MEETINGS:", "", *(blocks or ["(no meetings found)"]), "", "OPEN TASKS:", *(task_lines or ["(none)"])]
    return "\n".join(parts)
