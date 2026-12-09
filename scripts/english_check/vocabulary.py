from __future__ import annotations

import json
import re
import unicodedata
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent
WORD_LISTS = SCRIPTS / "english-words.json"
LEGACY_KEYS = SCRIPTS.parent / "pipeline" / "tacito" / "legacy_keys.json"
LEGACY_READERS = (
    "pipeline/tacito/legacy",
    "pipeline/tacito/migrate",
    "Sources/TacitoCore/LegacyKeys.swift",
    "Sources/TacitoCore/LegacyConfig.swift",
    "Sources/TacitoCore/MeetingFiles.swift",
)
BRAND = "Tácito"
LITERAL_ACCENTED = re.compile("[áéíóúñÁÉÍÓÚÑ¿¡]")
LEGACY_PART = re.compile(r"[^./\[\]{}]+")
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
WORD = re.compile(r"[^\W\d]+")
CAMEL = re.compile(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+|\d+")


def load_word_lists(path: Path = WORD_LISTS) -> tuple[frozenset[str], frozenset[str]]:
    lists = json.loads(path.read_text(encoding="utf-8"))
    words = frozenset(lists["words"])
    literal_words = (words - frozenset(lists["english_homographs"])) | frozenset(lists["spanish_function_words"])
    return words, literal_words


WORDS, LITERAL_WORDS = load_word_lists()


def spanish_words(text: str) -> list[str]:
    found = []
    for ident in IDENT.findall(text):
        for chunk in ident.split("_"):
            found += [part.lower() for part in CAMEL.findall(chunk) if part.lower() in WORDS]
    return found


def legacy_strings(node: object) -> set[str]:
    if isinstance(node, dict):
        return {k for k in node if isinstance(k, str)} | {s for v in node.values() for s in legacy_strings(v)}
    if isinstance(node, list):
        return {s for v in node for s in legacy_strings(v)}
    return {node} if isinstance(node, str) else set()


def load_legacy_tokens(path: Path = LEGACY_KEYS) -> frozenset[str]:
    try:
        strings = legacy_strings(json.loads(path.read_text(encoding="utf-8")))
    except (OSError, ValueError):
        return frozenset()
    return frozenset(strings | {part for s in strings for part in LEGACY_PART.findall(s)})


LEGACY_TOKENS = load_legacy_tokens()


def reads_legacy(path: Path) -> bool:
    return any(reader in path.as_posix() for reader in LEGACY_READERS)


def without_accents(text: str) -> str:
    return "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c))


def spanish_in_literal(text: str, path: Path) -> list[str]:
    text = text.replace(BRAND, "")
    if text in LEGACY_TOKENS and reads_legacy(path):
        return []
    found = LITERAL_ACCENTED.findall(text)
    for word in WORD.findall(text):
        for chunk in word.split("_"):
            found += [p.lower() for p in CAMEL.findall(without_accents(chunk)) or [chunk] if p.lower() in LITERAL_WORDS]
    return found
