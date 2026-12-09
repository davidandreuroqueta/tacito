from __future__ import annotations

import os
import re
from enum import StrEnum

from tacito import config, strings, text
from tacito.json_types import JsonObject

TEMPLATES_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "templates")
EMAIL_RE = re.compile(r"[^@\s<>]+@[^@\s<>]+\.\w+")


class Template(StrEnum):
    CLIENT = "client"
    INTERNAL = "internal"
    ONE_ON_ONE = "one-on-one"
    COMMITTEE = "committee"


TEMPLATES = tuple(Template)


def attendees(meta: JsonObject) -> list[dict[str, str]]:
    seen: dict[str, dict[str, str]] = {}
    for a in ((meta.get("event") or {}).get("attendees") or []) + (meta.get("attendees") or []):
        email = str(a.get("email") or "").strip().lower() if isinstance(a, dict) else ""
        if EMAIL_RE.fullmatch(email):
            seen.setdefault(email, {"name": " ".join(str(a.get("name") or "").split()), "email": email})
    for p in meta.get("participants") or []:
        email = str(p).strip().lower()
        if EMAIL_RE.fullmatch(email):
            seen.setdefault(email, {"name": "", "email": email})
    return list(seen.values())


def is_external(email: str) -> bool:
    internal = [x.lower().lstrip("@") for x in config.current()["internal_domains"]]
    return bool(internal) and email.rsplit("@", 1)[1] not in internal


def people_count(meta: JsonObject) -> int:
    if meta.get("participants"):
        return len(meta["participants"])
    return 1 + len(meta.get("voices") or []) if meta.get("voices") else 0


def choose_template(meta: JsonObject) -> Template:
    chosen = meta.get("template")
    if chosen in TEMPLATES:
        return Template(chosen)
    titles = f"{meta.get('title') or ''} {(meta.get('event') or {}).get('title') or ''}"
    if strings.matches("committee_word", " ".join(text.normalize_words(titles))):
        return Template.COMMITTEE
    if any(is_external(a["email"]) for a in attendees(meta)):
        return Template.CLIENT
    return Template.ONE_ON_ONE if people_count(meta) == 2 else Template.INTERNAL


def read_template(name: str) -> str:
    with open(os.path.join(TEMPLATES_DIR, f"{name}.md"), encoding="utf-8") as f:
        return f.read().strip()
