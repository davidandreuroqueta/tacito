from __future__ import annotations

import hashlib
import os
import stat

SKIPPED_NAMES = frozenset({"__pycache__", ".DS_Store", ".mypy_cache", ".pytest_cache", ".ruff_cache"})
SKIPPED_SUFFIXES = (".pyc",)


def _skipped(name: str) -> bool:
    return name in SKIPPED_NAMES or name.endswith(SKIPPED_SUFFIXES)


def _entry_digest(path: str) -> bytes:
    info = os.lstat(path)
    if stat.S_ISLNK(info.st_mode):
        return b"link\0" + os.readlink(path).encode()
    with open(path, "rb") as f:
        content = hashlib.file_digest(f, "sha256").digest()
    executable = b"x" if info.st_mode & stat.S_IXUSR else b"-"
    return b"file\0" + executable + content


def _entries(root: str) -> list[str]:
    found: list[str] = []
    for folder, dirs, names in os.walk(root, followlinks=False):
        dirs[:] = [directory for directory in dirs if not _skipped(directory)]
        linked = [directory for directory in dirs if os.path.islink(os.path.join(folder, directory))]
        found += [os.path.join(folder, n) for n in [*names, *linked] if not _skipped(n)]
    return sorted(found)


def folder_digest(root: str) -> str:
    digest = hashlib.sha256()
    for path in _entries(root):
        rel = os.path.relpath(path, root).encode()
        digest.update(rel + b"\0" + _entry_digest(path) + b"\n")
    return digest.hexdigest()
