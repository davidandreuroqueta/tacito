from __future__ import annotations

import json
import os
import shutil
import sys
import unicodedata
from collections.abc import Callable

from tacito import config, files, json_line, legacy
from tacito.cli_args import UsageError
from tacito.json_types import JsonObject

USAGE = "glossary list | add <term> | remove <term>"
KEY = "extra_glossary"
LEGACY_KEYS = tuple(old for old, new in legacy.TABLE["kinds"]["config"]["rename"].items() if new == KEY)
MAX_TERM = 80
MAX_TERMS = 500

Change = Callable[[list[str]], list[str]]


def clean_term(raw: str) -> str:
    term = raw.strip()
    if not term:
        raise ValueError("the term is empty")
    if len(term) > MAX_TERM:
        raise ValueError(f"the term is longer than {MAX_TERM} characters")
    if any(unicodedata.category(ch) == "Cc" for ch in term):
        raise ValueError("the term must be a single line")
    return term


def deduped(terms: list[str]) -> list[str]:
    seen: dict[str, str] = {}
    for term in terms:
        seen.setdefault(term.casefold(), term)
    return list(seen.values())


def _terms_in(doc: JsonObject) -> list[str]:
    value = legacy.upgrade("config", doc).get(KEY, [])
    if not isinstance(value, list) or not all(isinstance(t, str) for t in value):
        raise ValueError(f"{KEY} in the config must be a list of text")
    return value


def _refuse_hidden_legacy_config(path: str) -> None:
    legacy_config = os.path.join(os.path.expanduser(config.LEGACY_CONFIG_DIR), "config.json")
    if not os.environ.get("TACITO_CONFIG") and os.path.isfile(legacy_config):
        raise ValueError(f"{path} does not exist yet and the old config would stop being read: open the app first")


def _write(path: str, doc: JsonObject, terms: list[str]) -> None:
    for old in LEGACY_KEYS:
        doc.pop(old, None)
    doc[KEY] = terms
    if os.path.exists(path):
        shutil.copy2(path, path + ".bak")
    files.write_text_atomic(path, files.json_text(doc, indent=2) + "\n")


def edit(change: Change) -> list[str]:
    path = config.config_path()
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with files.file_lock(path + ".lock"):
        exists = os.path.exists(path)
        if not exists:
            _refuse_hidden_legacy_config(path)
        doc = config.read_object(path) if exists else {}
        before = _terms_in(doc)
        after = deduped(change(list(before)))
        if after != before:
            _write(path, doc, after)
    config.reset()
    return after


def add(term: str) -> Change:
    def change(terms: list[str]) -> list[str]:
        if any(t.casefold() == term.casefold() for t in terms):
            return terms
        if len(deduped(terms)) >= MAX_TERMS:
            raise ValueError(f"the dictionary is full ({MAX_TERMS} terms): remove some first")
        return [*terms, term]

    return change


def remove(term: str) -> Change:
    return lambda terms: [t for t in terms if t.casefold() != term.casefold()]


def listing(terms: list[str] | None = None) -> JsonObject:
    cfg = config.current()
    return {
        "ok": True,
        "terms": deduped(cfg.get(KEY, []) if terms is None else terms),
        "base": deduped(cfg["glossary"]),
    }


def parse(args: list[str]) -> tuple[str, str | None]:
    action, rest = (args[0], args[1:]) if args else ("", [])
    if action == "list" and not rest:
        return action, None
    if action not in ("add", "remove"):
        raise UsageError(f"usage: {USAGE}")
    return action, clean_term(" ".join(rest))


def run(action: str, term: str | None) -> JsonObject:
    if term is None:
        return listing()
    return listing(edit(add(term) if action == "add" else remove(term)))


def main(args: list[str]) -> int:
    try:
        action, term = parse(args)
    except ValueError as e:
        print(json.dumps({"ok": False, "error": json_line.error_text(str(e))}, ensure_ascii=False))
        return 2
    result = json_line.answer(lambda: run(action, term), sys.stdout)
    return 0 if result is not None else 1
