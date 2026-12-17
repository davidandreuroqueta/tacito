from __future__ import annotations

import json
import re
from collections.abc import Iterable
from pathlib import Path

from english_check.code_literals import code_literals
from english_check.python_literals import STRING, python_literals
from english_check.swift_literals import swift_literals
from english_check.vocabulary import BRAND, SCRIPTS, spanish_in_literal, spanish_words

ACCENTED = re.compile("[áéíóúñÁÉÍÓÚÑ¿¡«»]")
LINE_COMMENT = re.compile(r"\s(#|//).*$")
PY_DEFINITION = re.compile(r"^\s*(async\s+def|def|class)\s|^[A-Za-z_]\w*\s*(:[^=]+)?=[^=]")
SWIFT_DEFINITION = re.compile(r"\b(func|var|let|struct|enum|class|case|protocol|typealias)\b")
RUST_DEFINITION = re.compile(r"\b(fn|let|const|static|struct|enum|trait|mod|type|impl|macro_rules)\b")
WEB_DEFINITION = re.compile(r"\b(function|let|const|class|type|interface|enum|import)\b|^\s*(\.|--)[a-z]")
DEFINITIONS = {
    ".py": PY_DEFINITION,
    ".rs": RUST_DEFINITION,
    **dict.fromkeys((".ts", ".js", ".svelte", ".css"), WEB_DEFINITION),
}
WEB_SUFFIXES = {".ts", ".js", ".svelte"}
LITERAL_SUFFIXES = {".py", ".swift", ".rs"} | WEB_SUFFIXES
SUFFIXES = LITERAL_SUFFIXES | {".css", ".sh", ".m", ".h"}
ALLOWED = (
    "Localizable.xcstrings",
    "Fixtures.xcstrings",
    "Resources/es.lproj/",
    "pipeline/tacito/locales/es.json",
    "pipeline/tacito/legacy_keys.json",
    "Sources/TacitoCore/LegacyKeys.swift",
    "Tests/ContractSamples/legacy-v2/",
    "desktop/locales/desktop.json",
    "scripts/english-words.json",
    "scripts/english_check/",
    "scripts/check-english.py",
    "scripts/test_check_english.py",
)
VENDORED = {
    ".venv",
    "venv",
    "site-packages",
    ".build",
    "node_modules",
    "target",
    "dist",
    "gen",
    "__pycache__",
    ".git",
    ".locks",
}
ALLOWLIST = SCRIPTS / "english-allowlist.json"


def load_allowlist(path: Path = ALLOWLIST) -> tuple[tuple[str, ...], frozenset[tuple[str, str]]]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return (), frozenset()
    allowed_files = tuple(entry["path"] for entry in data.get("files", []))
    literals = frozenset((entry["path"], entry["literal"]) for entry in data.get("literals", []))
    return allowed_files, literals


ALLOWED_FILES, ALLOWED_LITERALS = load_allowlist()


def allowed_literal(path: Path, text: str) -> bool:
    return any(path.as_posix().endswith(file) and text == literal for file, literal in ALLOWED_LITERALS)


def is_definition(path: Path, line: str) -> bool:
    return bool(DEFINITIONS.get(path.suffix, SWIFT_DEFINITION).search(line))


def literals_of(path: Path, source: str) -> Iterable[tuple[int, str]]:
    if path.suffix == ".py":
        return python_literals(source)
    if path.suffix == ".swift":
        return swift_literals(source)
    return code_literals(source, path.suffix)


def inspect(path: Path, definitions_only: bool) -> list[str]:
    problems = []
    for number, raw in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        line = raw.replace(BRAND, "")
        if definitions_only:
            if not is_definition(path, line):
                continue
            line = LINE_COMMENT.sub("", STRING.sub('""', line))
        words = spanish_words(line) + ACCENTED.findall(line)
        problems += [f"{path}:{number}: {word}" for word in dict.fromkeys(words)]
    return problems


def inspect_literals(path: Path) -> list[str]:
    if path.suffix not in LITERAL_SUFFIXES:
        return []
    source = path.read_text(encoding="utf-8", errors="replace")
    found: dict[tuple[int, str], None] = {}
    for number, text in literals_of(path, source):
        if not allowed_literal(path, text):
            found.update(dict.fromkeys((number, word) for word in spanish_in_literal(text, path)))
    return [f"{path}:{number}: {word}" for number, word in sorted(found)]


def files_under(arg: str) -> list[Path]:
    root = Path(arg)
    candidates = [root] if root.is_file() else sorted(p for p in root.rglob("*") if p.suffix in SUFFIXES)
    allowed = ALLOWED + ALLOWED_FILES
    return [p for p in candidates if not VENDORED.intersection(p.parts) and not any(a in p.as_posix() for a in allowed)]


def name_problems(path: str) -> list[str]:
    if any(a in path for a in ALLOWED):
        return []
    stem = path.replace("/", "_").replace("-", "_").replace(".", "_")
    return [f"{path}: {word}" for word in dict.fromkeys(spanish_words(stem))]
