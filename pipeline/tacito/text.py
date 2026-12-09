from __future__ import annotations

import re
import unicodedata


def normalize_words(t: str) -> list[str]:
    t = unicodedata.normalize("NFKD", t.lower())
    t = "".join(ch for ch in t if not unicodedata.combining(ch))
    return re.findall(r"\w+", t)


def normalize_name(t: str) -> str:
    return " ".join(normalize_words(t))


def strip_dashes(t: str) -> str:
    t = re.sub(r"(?m)^(\s*)[—–]\s+", r"\1- ", t)
    t = re.sub(r"(\d)\s*[—–]\s*(\d)", r"\1-\2", t)
    t = re.sub(r"\s*[—–]+\s*", ", ", t)
    t = re.sub(r",\s*([,.:;])", r"\1", t)
    return t.strip()


SCREENSHOT_MARKER = "[screenshot]"


def notes_for_model(md: str) -> str:
    return re.sub(r"!\[[^\]]*\]\([^)]*\)", SCREENSHOT_MARKER, md).strip()


def hms(s: float) -> str:
    s = int(s)
    return f"{s // 3600:02d}:{s % 3600 // 60:02d}:{s % 60:02d}"
