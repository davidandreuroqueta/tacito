from __future__ import annotations

import contextlib
import json
import os
import re
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path

from tacito import files, platforms
from tacito.json_types import JsonObject

CHATS_DIR = "chats"
SESSION_ID = re.compile(r"^[A-Za-z0-9-]{8,64}$")
MAX_CONTEXT_CHARS = 150_000
MAX_TURNS = 20
MAX_IDLE_S = 24 * 3600
PRIVATE_FILE = 0o600
PRIVATE_DIR = 0o700


def check_id(session_id: str) -> str:
    if not SESSION_ID.match(session_id):
        raise ValueError("--session must have 8 to 64 letters, digits or dashes")
    return session_id


def chats_dir() -> str:
    return os.path.join(os.path.expanduser(platforms.cache_dir()), CHATS_DIR)


def path(session_id: str) -> str:
    return os.path.join(chats_dir(), f"{check_id(session_id)}.json")


@dataclass
class State:
    id: str
    provider: str
    model: str
    folders: list[str] = field(default_factory=list)
    turns: int = 0
    context_chars: int = 0
    claude_session: str = field(default_factory=lambda: str(uuid.uuid4()))
    claude_cost_usd: float = 0.0
    messages: list[JsonObject] = field(default_factory=list)

    def as_json(self) -> JsonObject:
        return {
            "id": self.id,
            "provider": self.provider,
            "model": self.model,
            "folders": self.folders,
            "turns": self.turns,
            "context_chars": self.context_chars,
            "claude_session": self.claude_session,
            "claude_cost_usd": self.claude_cost_usd,
            "messages": self.messages,
        }

    def fits(self, provider: str, model: str, more_chars: int) -> bool:
        same = self.provider == provider and self.model == model
        return same and self.turns < MAX_TURNS and self.context_chars + more_chars <= MAX_CONTEXT_CHARS


def _texts(value: object) -> list[str]:
    return [v for v in value if isinstance(v, str)] if isinstance(value, list) else []


def _messages(value: object) -> list[JsonObject]:
    if not isinstance(value, list):
        return []
    return [
        {"role": m["role"], "content": m["content"]}
        for m in value
        if isinstance(m, dict) and m.get("role") in ("user", "assistant") and isinstance(m.get("content"), str)
    ]


def _number(value: object, kind: type[int] | type[float]) -> int | float:
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return kind(value)
    return kind(0)


def from_json(doc: JsonObject) -> State | None:
    fields = (doc.get("id"), doc.get("provider"), doc.get("model"), doc.get("claude_session"))
    if not all(isinstance(f, str) and f for f in fields):
        return None
    return State(
        id=str(doc["id"]),
        provider=str(doc["provider"]),
        model=str(doc["model"]),
        folders=_texts(doc.get("folders")),
        turns=int(_number(doc.get("turns"), int)),
        context_chars=int(_number(doc.get("context_chars"), int)),
        claude_session=str(doc["claude_session"]),
        claude_cost_usd=float(_number(doc.get("claude_cost_usd"), float)),
        messages=_messages(doc.get("messages")),
    )


def load(session_id: str) -> State | None:
    try:
        with open(path(session_id), encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError):
        return None
    return from_json(doc) if isinstance(doc, dict) else None


def sent_folders(session_id: str) -> list[str]:
    state = load(session_id)
    return state.folders if state is not None else []


def remove_idle(now: float) -> None:
    for chat in Path(chats_dir()).glob("*.json"):
        with contextlib.suppress(OSError):
            if now - chat.stat().st_mtime > MAX_IDLE_S:
                chat.unlink()


def save(state: State) -> None:
    target = path(state.id)
    os.makedirs(os.path.dirname(target), mode=PRIVATE_DIR, exist_ok=True)
    remove_idle(time.time())
    files.write_json_atomic(target, state.as_json())
    os.chmod(target, PRIVATE_FILE)


def end(session_id: str) -> bool:
    target = path(session_id)
    with contextlib.suppress(FileNotFoundError):
        os.remove(target)
        return True
    return False
