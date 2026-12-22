from __future__ import annotations

import contextlib
import json
import os
import re
import sqlite3
from datetime import datetime
from typing import Any

from tacito import config, files, storage, strings, text, voices
from tacito.index_values import as_text, as_texts, minutes_of, shown_date, stored_people
from tacito.json_types import JsonObject

MEETING_COLUMNS = "folder, date, title, app, duration_min, participants, state, project"
WAIT_FOR_A_REBUILD_S = 60


def db() -> sqlite3.Connection:
    os.makedirs(config.meetings_dir(), exist_ok=True)
    connection = sqlite3.connect(config.index_path(), timeout=WAIT_FOR_A_REBUILD_S)
    files.close_to_others(config.index_path())
    connection.execute("""CREATE TABLE IF NOT EXISTS meetings(folder TEXT PRIMARY KEY, date TEXT, title TEXT, app TEXT,
                 duration_min INTEGER, participants TEXT, state TEXT, project TEXT DEFAULT '')""")
    connection.execute("""CREATE VIRTUAL TABLE IF NOT EXISTS texts USING fts5(folder UNINDEXED, title, participants,
                 summary, text, notes, tokenize='unicode61 remove_diacritics 2')""")
    return connection


def _read_text(folder: str, name: str) -> str:
    with contextlib.suppress(OSError), open(storage.path(folder, name), encoding="utf-8") as f:
        return f.read()
    return ""


def _people(meta: JsonObject) -> list[str]:
    named_voices = [v for v in as_texts(meta.get("voices")) if not voices.is_placeholder(v)]
    return list(dict.fromkeys(as_texts(meta.get("participants")) + named_voices))


def _spoken_text(turns: object) -> str:
    if not isinstance(turns, list):
        return ""
    return " ".join(t["text"] for t in turns if isinstance(t, dict) and isinstance(t.get("text"), str))


def _same_folder(a: str, b: str) -> bool:
    return os.path.normcase(os.path.normpath(a)) == os.path.normcase(os.path.normpath(b))


def _forget(connection: sqlite3.Connection, folder: str) -> None:
    stored = [row[0] for row in connection.execute("SELECT folder FROM meetings UNION SELECT folder FROM texts")]
    for spelling in [s for s in stored if isinstance(s, str) and _same_folder(s, folder)]:
        connection.execute("DELETE FROM meetings WHERE folder = ?", (spelling,))
        connection.execute("DELETE FROM texts WHERE folder = ?", (spelling,))


def _index_into(connection: sqlite3.Connection, folder: str) -> bool:
    folder = os.path.normpath(os.path.abspath(folder))
    try:
        meta = storage.read_meta(folder)
    except (OSError, ValueError):
        return False
    body = _spoken_text(storage.read_doc(folder, "transcript.json", kind="transcript", default=[]))
    people = _people(meta)
    title = as_text(meta.get("title"))
    row = (
        folder,
        as_text(meta.get("start")),
        title,
        as_text(meta.get("app")),
        minutes_of(meta.get("duration_s")),
        json.dumps(people, ensure_ascii=False),
        as_text(meta.get("state")),
        as_text(meta.get("project")),
    )
    connection.execute(f"INSERT INTO meetings ({MEETING_COLUMNS}) VALUES (?,?,?,?,?,?,?,?)", row)
    notes = text.notes_for_model(_read_text(folder, "notes.md"))
    connection.execute(
        "INSERT INTO texts VALUES (?,?,?,?,?,?)",
        (folder, title, ", ".join(people), _read_text(folder, "summary.md"), body, notes),
    )
    return True


def _index_or_skip(connection: sqlite3.Connection, folder: str) -> bool:
    try:
        return _index_into(connection, folder)
    except (TypeError, ValueError, KeyError, AttributeError, RecursionError) as e:
        storage.log(f"index: skipping {os.path.basename(folder)} ({type(e).__name__}: {e})")
        return False


def index_one(folder: str) -> bool:
    with contextlib.closing(db()) as connection:
        with connection:
            _forget(connection, folder)
            indexed = _index_or_skip(connection, folder)
        write_index_md(connection)
    return indexed


def index_all() -> int:
    with contextlib.closing(db()) as connection:
        with connection:
            connection.execute("DELETE FROM meetings")
            connection.execute("DELETE FROM texts")
            indexed = sum(_index_or_skip(connection, folder) for folder in storage.meeting_folders())
        write_index_md(connection)
    return indexed


def _ensure_built(connection: sqlite3.Connection) -> bool:
    if connection.execute("SELECT 1 FROM meetings LIMIT 1").fetchone() or not storage.meeting_folders():
        return False
    index_all()
    return True


def write_index_md(connection: sqlite3.Connection) -> None:
    rows = connection.execute(f"SELECT {MEETING_COLUMNS} FROM meetings ORDER BY date DESC").fetchall()
    columns = strings.t("index.columns").split(" | ")
    out = [
        f"# {strings.t('index.heading')}",
        "",
        strings.t("index.summary", count=len(rows), updated=f"{datetime.now():%Y-%m-%d %H:%M}"),
        "",
        "| " + " | ".join(columns) + " |",
        "|" + "---|" * len(columns),
    ]
    for folder, date, title, app, minutes, people, state, project in rows:
        names = ", ".join(stored_people(people)[:4])
        shown = os.path.basename(storage.path(folder, "notes.md")) if state == storage.State.NOTES else "transcript.md"
        link = f"{os.path.basename(folder)}/{shown}"
        out.append(
            f"| {shown_date(date)} | [{as_text(title).replace('|', '/')}]({link.replace(' ', '%20')}) "
            f"| {app} | {(project or '').replace('|', '/')} | {minutes} | {names.replace('|', '/')} | {state} |"
        )
    files.write_text_atomic(os.path.join(config.meetings_dir(), "INDEX.md"), "\n".join(out) + "\n")


def fts_query(q: str) -> str:
    if '"' in q or any(op in q.split() for op in ("AND", "OR", "NOT", "NEAR")):
        return q
    words = re.findall(r"\w+", q)
    return " ".join(f'"{w}"' for w in words[:-1]) + (f' "{words[-1]}"*' if words else "")


QUALIFIED_COLUMNS = ", ".join(f"r.{column}" for column in MEETING_COLUMNS.split(", "))
SQL_FTS = (
    f"SELECT {QUALIFIED_COLUMNS}, snippet(texts, -1, '«', '»', '…', 14) "
    "FROM texts JOIN meetings r ON r.folder = texts.folder WHERE texts MATCH ? "
    "ORDER BY bm25(texts, 0, 8.0, 4.0, 2.0, 1.0, 3.0) LIMIT ?"
)
SQL_LIKE = (
    f"SELECT {QUALIFIED_COLUMNS}, '' "
    "FROM texts JOIN meetings r ON r.folder = texts.folder "
    "WHERE texts.text LIKE ? OR texts.title LIKE ? OR texts.notes LIKE ? ORDER BY r.date DESC LIMIT ?"
)


def row_dict(row: tuple[Any, ...], snippet: str | None = None) -> JsonObject:
    folder, date, title, app, minutes, people, state, project = row[:8]
    return {
        "folder": folder,
        "date": shown_date(date),
        "title": title,
        "app": app,
        "duration_min": minutes,
        "participants": stored_people(people),
        "state": state,
        "project": project or "",
        "snippet": snippet,
    }


def search_rows(connection: sqlite3.Connection, q: str, n: int) -> list[tuple[Any, ...]]:
    try:
        return connection.execute(SQL_FTS, (fts_query(q), n)).fetchall()
    except sqlite3.OperationalError:
        like = f"%{q}%"
        return connection.execute(SQL_LIKE, (like, like, like, n)).fetchall()


def search(q: str, n: int = 50) -> list[JsonObject]:
    with contextlib.closing(db()) as connection:
        _ensure_built(connection)
        rows = search_rows(connection, q, n)
    return [row_dict(row, row[8]) for row in rows]


def list_recent(n: int = 20) -> list[JsonObject]:
    with contextlib.closing(db()) as connection:
        _ensure_built(connection)
        rows = connection.execute(f"SELECT {MEETING_COLUMNS} FROM meetings ORDER BY date DESC LIMIT ?", (n,)).fetchall()
    return [row_dict(row) for row in rows]
