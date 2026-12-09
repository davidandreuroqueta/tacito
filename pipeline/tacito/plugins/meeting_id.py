from __future__ import annotations

import contextlib
import hashlib
import hmac
import os
import tempfile

from tacito import config

OPAQUE_ID_CHARS = 32
MEETING_ID_KEY = ".meeting-id-key"
MEETING_ID_KEY_BYTES = 32


def _key_path() -> str:
    data_dir: str = config.current()["plugins"]["data"]
    return os.path.join(os.path.expanduser(data_dir), MEETING_ID_KEY)


def _read_key(path: str) -> bytes | None:
    try:
        with open(path, "rb") as f:
            key = f.read()
    except FileNotFoundError:
        return None
    return key if len(key) >= MEETING_ID_KEY_BYTES else None


def _create_key(path: str) -> bytes:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".meeting-id-key.")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(os.urandom(MEETING_ID_KEY_BYTES))
        try:
            os.link(tmp, path)
        except FileExistsError:
            if _read_key(path) is None:
                os.replace(tmp, path)
    finally:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(tmp)
    key = _read_key(path)
    if key is None:
        raise OSError(f"could not create {path}")
    return key


def meeting_id_key() -> bytes:
    path = _key_path()
    return _read_key(path) or _create_key(path)


def opaque_meeting_id(folder_name: str, plugin: str) -> str:
    message = f"{plugin}\0{folder_name}".encode()
    return hmac.new(meeting_id_key(), message, hashlib.sha256).hexdigest()[:OPAQUE_ID_CHARS]
