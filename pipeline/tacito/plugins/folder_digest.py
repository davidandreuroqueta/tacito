from __future__ import annotations

import errno
import hashlib
import os
import stat
from collections.abc import Callable, Iterable
from pathlib import Path

FINDER_FILE = ".DS_Store"
LeftOut = Callable[[str, list[str]], Iterable[str]]


def _nothing(folder: str, names: list[str]) -> Iterable[str]:
    return ()


def _check_link(path: str, root: str) -> None:
    if not Path(os.path.realpath(path)).is_relative_to(os.path.realpath(root)):
        reason = f"{os.path.relpath(path, root)} is a link that leaves the plugin folder"
        raise PermissionError(errno.EPERM, reason)


def _entry_digest(path: str, root: str) -> bytes:
    info = os.lstat(path)
    if stat.S_ISLNK(info.st_mode):
        _check_link(path, root)
        return b"link\0" + os.readlink(path).encode()
    with open(path, "rb") as f:
        content = hashlib.file_digest(f, "sha256").digest()
    executable = b"x" if info.st_mode & stat.S_IXUSR else b"-"
    return b"file\0" + executable + content


def _entries(root: str, left_out: LeftOut) -> list[str]:
    found: list[str] = []
    for folder, dirs, names in os.walk(root, followlinks=False):
        skipped = set(left_out(folder, [*dirs, *names]))
        dirs[:] = [directory for directory in dirs if directory not in skipped]
        linked = [directory for directory in dirs if os.path.islink(os.path.join(folder, directory))]
        files = [name for name in names if name not in skipped and name != FINDER_FILE]
        found += [os.path.join(folder, name) for name in [*files, *linked]]
    return sorted(found)


def folder_digest(root: str, left_out: LeftOut = _nothing) -> str:
    digest = hashlib.sha256()
    for path in _entries(root, left_out):
        rel = os.path.relpath(path, root).encode()
        digest.update(rel + b"\0" + _entry_digest(path, root) + b"\n")
    return digest.hexdigest()
