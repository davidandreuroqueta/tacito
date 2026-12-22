from __future__ import annotations

import json
import os
import subprocess
import sys
from collections.abc import Callable
from html import escape
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OSASCRIPT = "/usr/bin/osascript"
TIMEOUT_S = 60.0
STATE_FILE = "notes.json"
DEFAULTS = {"FOLDER": "Tacito", "TASKS_HEADING": "Tasks", "NOTES_HEADING": "Notes"}

Creator = Callable[[str, str], str]


def _text(value: object) -> str:
    return value.strip() if isinstance(value, str) else ""


def _dicts(value: object) -> list[dict[str, object]]:
    return [x for x in value if isinstance(x, dict)] if isinstance(value, list) else []


def _object(value: object) -> dict[str, object]:
    return value if isinstance(value, dict) else {}


def _setting(config: dict[str, object], key: str) -> str:
    return _text(config.get(key)) or DEFAULTS[key]


def _sections(data: dict[str, object]) -> list[dict[str, object]]:
    return _dicts(_object(data.get("summary")).get("sections"))


def _items(values: list[str]) -> str:
    return "<ul>" + "".join(f"<li>{v}</li>" for v in values) + "</ul>" if values else ""


def _task(task: dict[str, object]) -> str:
    box = "&#9745;" if task.get("done") else "&#9744;"
    extra = ", ".join(x for x in (_text(task.get("owner")), _text(task.get("due"))) if x)
    text = escape(_text(task.get("text")))
    return f"{box} {text} ({escape(extra)})" if extra else f"{box} {text}"


def has_content(data: dict[str, object]) -> bool:
    return bool(_sections(data) or _dicts(data.get("tasks")) or _text(data.get("notes")))


def build_body(meeting: dict[str, object], data: dict[str, object], config: dict[str, object]) -> str:
    title = _text(meeting.get("title")) or _text(meeting.get("id"))
    parts = [f"<h1>{escape(title)}</h1>"]
    details = " &middot; ".join(escape(x) for x in (_text(meeting.get("date")), _text(meeting.get("app"))) if x)
    if details:
        parts.append(f"<div>{details}</div>")
    for section in _sections(data):
        heading = _text(section.get("title"))
        if heading:
            parts.append(f"<h2>{escape(heading)}</h2>")
        points = section.get("points")
        parts.append(_items([escape(_text(p)) for p in points if _text(p)] if isinstance(points, list) else []))
    tasks = [_task(t) for t in _dicts(data.get("tasks")) if _text(t.get("text"))]
    if tasks:
        parts.append(f"<h2>{escape(_setting(config, 'TASKS_HEADING'))}</h2>")
        parts.append(_items(tasks))
    notes = _text(data.get("notes"))
    if notes:
        parts.append(f"<h2>{escape(_setting(config, 'NOTES_HEADING'))}</h2>")
        parts.extend(f"<div>{escape(line) or '<br>'}</div>" for line in notes.splitlines())
    return "".join(p for p in parts if p)


def load_state(state_dir: str) -> dict[str, str]:
    try:
        with open(os.path.join(state_dir, STATE_FILE), encoding="utf-8") as f:
            found = json.load(f)
    except (OSError, ValueError):
        return {}
    return {str(k): str(v) for k, v in found.items()} if isinstance(found, dict) else {}


def save_state(state_dir: str, state: dict[str, str]) -> None:
    os.makedirs(state_dir, exist_ok=True)
    target = os.path.join(state_dir, STATE_FILE)
    with open(target + ".tmp", "w", encoding="utf-8") as f:
        json.dump(state, f, ensure_ascii=False, indent=2)
    os.replace(target + ".tmp", target)


def create_note(folder: str, body: str) -> str:
    done = subprocess.run(
        [OSASCRIPT, "-l", "JavaScript", str(ROOT / "create-note.js"), folder],
        input=body,
        capture_output=True,
        encoding="utf-8",
        timeout=TIMEOUT_S,
        check=False,
    )
    if done.returncode != 0:
        raise RuntimeError(f"osascript failed ({done.returncode}): {done.stderr.strip()[:300]}")
    return done.stdout.strip()


def handle(envelope: dict[str, object], create: Creator | None = None) -> dict[str, object]:
    meeting = _object(envelope.get("meeting"))
    data = _object(envelope.get("data"))
    config = _object(envelope.get("config"))
    meeting_id = _text(meeting.get("id"))
    state_dir = _text(envelope.get("state_dir"))
    if not meeting_id or not state_dir:
        return {"ok": False, "error": "envelope without meeting id or state_dir"}
    state = load_state(state_dir)
    if meeting_id in state:
        return {"ok": True, "skipped": "note already exists"}
    if not has_content(data):
        return {"ok": True, "skipped": "nothing to write yet"}
    state[meeting_id] = (create or create_note)(_setting(config, "FOLDER"), build_body(meeting, data, config))
    save_state(state_dir, state)
    return {"ok": True}


def main() -> None:
    try:
        result = handle(json.load(sys.stdin))
    except Exception as e:
        result = {"ok": False, "error": f"{type(e).__name__}: {e}"[:400]}
    print(json.dumps(result))


if __name__ == "__main__":
    main()
