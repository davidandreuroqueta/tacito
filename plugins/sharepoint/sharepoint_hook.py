from __future__ import annotations

import json
import os
import re
import sys

STATE_FILE = "files.json"
MAX_NAME = 120
UNDATED = "undated"
CARD_TITLE = "Saved for SharePoint"
START = re.compile(r"^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})")
WHITESPACE = re.compile(r"\s+")
FORBIDDEN = re.compile(r'[\x00-\x1f\x7f"*:<>?/\\|]')


def _text(value: object) -> str:
    return value.strip() if isinstance(value, str) else ""


def _object(value: object) -> dict[str, object]:
    return value if isinstance(value, dict) else {}


def _dicts(value: object) -> list[dict[str, object]]:
    return [x for x in value if isinstance(x, dict)] if isinstance(value, list) else []


def safe_name(text: str) -> str:
    name = FORBIDDEN.sub("-", WHITESPACE.sub(" ", text)).strip(" .")
    return name[:MAX_NAME].strip(" .")


def _title(meeting: dict[str, object]) -> str:
    return _text(meeting.get("title")) or _text(meeting.get("id"))


def relative_path(meeting: dict[str, object], person: str) -> str:
    title = safe_name(_title(meeting))
    found = START.match(_text(meeting.get("start")))
    if found is None:
        return f"{safe_name(person)}/{UNDATED}/{title}.md"
    year, month, day, hour, minute = found.groups()
    stem = safe_name(f"{year}-{month}-{day} {hour}{minute} {title}")
    return f"{safe_name(person)}/{year}-{month}/{stem}.md"


def _clock(seconds: object) -> str:
    total = int(seconds) if isinstance(seconds, (int, float)) and seconds > 0 else 0
    return f"{total // 3600:02d}:{total % 3600 // 60:02d}:{total % 60:02d}"


def _lines(turns: list[dict[str, object]]) -> list[str]:
    lines = []
    for turn in _dicts(turns):
        said = " ".join(_text(turn.get("text")).split())
        if said:
            lines.append(f"[{_clock(turn.get('start'))}] {_text(turn.get('speaker')) or '?'}: {said}")
    return lines


def _quoted(value: object) -> str:
    return json.dumps(value, ensure_ascii=False)


def _strings(value: object) -> list[str]:
    return [x for x in value if isinstance(x, str)] if isinstance(value, list) else []


def render(meeting: dict[str, object], turns: list[dict[str, object]], person: str) -> str:
    fields = [
        ("title", _quoted(_title(meeting))),
        ("start", _quoted(_text(meeting.get("start")))),
        ("app", _quoted(_text(meeting.get("app")))),
        ("participants", _quoted(_strings(meeting.get("participants")))),
        ("recorded_by", _quoted(person)),
        ("meeting_id", _quoted(_text(meeting.get("id")))),
    ]
    head = "\n".join(f"{key}: {value}" for key, value in fields)
    return f"---\n{head}\n---\n\n" + "".join(line + "\n" for line in _lines(turns))


def load_state(state_dir: str) -> dict[str, str]:
    try:
        with open(os.path.join(state_dir, STATE_FILE), encoding="utf-8") as f:
            found = json.load(f)
    except (OSError, ValueError):
        return {}
    return {str(k): str(v) for k, v in found.items()} if isinstance(found, dict) else {}


def write_atomic(path: str, text: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(path + ".tmp", path)


def save_state(state_dir: str, state: dict[str, str]) -> None:
    write_atomic(os.path.join(state_dir, STATE_FILE), json.dumps(state, ensure_ascii=False, indent=2))


def _inside(folder: str, relative: str) -> str | None:
    path = os.path.normpath(os.path.join(folder, relative))
    return path if path.startswith(os.path.join(folder, "")) else None


def _remove(folder: str, relative: str | None) -> None:
    path = _inside(folder, relative) if relative else None
    if path and os.path.isfile(path):
        os.remove(path)


def _settings(config: dict[str, object]) -> tuple[str, str, re.Pattern[str] | None] | str:
    folder, person = _text(config.get("FOLDER")), _text(config.get("PERSON"))
    for key, value in (("FOLDER", folder), ("PERSON", person)):
        if not value:
            return f"the {key} setting is empty"
    exclude = _text(config.get("EXCLUDE"))
    try:
        pattern = re.compile(exclude, re.IGNORECASE) if exclude else None
    except re.error as e:
        return f"the EXCLUDE setting is not a valid regular expression: {e}"
    return os.path.normpath(os.path.expanduser(folder)), person, pattern


def handle(envelope: dict[str, object]) -> dict[str, object]:
    meeting = _object(envelope.get("meeting"))
    meeting_id = _text(meeting.get("id"))
    state_dir = _text(envelope.get("state_dir"))
    if not meeting_id or not state_dir:
        return {"ok": False, "error": "envelope without meeting id or state_dir"}
    settings = _settings(_object(envelope.get("config")))
    if isinstance(settings, str):
        return {"ok": False, "error": settings}
    folder, person, exclude = settings
    if not os.path.isdir(folder):
        return {"ok": False, "error": f"the folder {folder} does not exist: check that OneDrive is running and syncing"}
    state = load_state(state_dir)
    previous = state.get(meeting_id)
    if exclude is not None and exclude.search(_title(meeting)):
        _remove(folder, previous)
        if state.pop(meeting_id, None) is not None:
            save_state(state_dir, state)
        return {"ok": True, "skipped": "excluded by title"}
    turns = _dicts(_object(envelope.get("data")).get("transcript"))
    if not _lines(turns):
        return {"ok": True, "skipped": "empty transcript"}
    relative = relative_path(meeting, person)
    write_atomic(os.path.join(folder, relative), render(meeting, turns, person))
    if previous != relative:
        _remove(folder, previous)
    state[meeting_id] = relative
    save_state(state_dir, state)
    card = {"id": "sharepoint", "title": CARD_TITLE, "subtitle": relative, "state": "ok"}
    return {"ok": True, "cards": [card]}


def main() -> None:
    try:
        result = handle(json.load(sys.stdin))
    except Exception as e:
        result = {"ok": False, "error": f"{type(e).__name__}: {e}"[:400]}
    print(json.dumps(result))


if __name__ == "__main__":
    main()
