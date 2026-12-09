from __future__ import annotations

import json
import os
import sys
import tempfile

from tacito import config, legacy
from tacito.json_types import JsonObject


def _create_exclusive(path: str, doc: JsonObject) -> bool:
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".migrating-", suffix=".json")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=2)
            f.write("\n")
        try:
            os.link(tmp, path)
        except FileExistsError:
            return False
        return True
    finally:
        os.unlink(tmp)


def _bring_voice_library(old_dir: str, new_dir: str, upgraded: JsonObject) -> None:
    voices = upgraded.get("voices")
    if isinstance(voices, dict) and "library" in voices:
        return
    old_library = os.path.join(old_dir, legacy.FILE_NAMES["voices.json"])
    new_library = os.path.join(new_dir, "voices.json")
    if os.path.isfile(old_library) and not os.path.exists(new_library):
        _create_exclusive(new_library, legacy.upgrade("voice_library", config.read_object(old_library)))


def migrate_config_dir(old_dir: str, new_dir: str) -> bool:
    old_dir, new_dir = os.path.expanduser(old_dir), os.path.expanduser(new_dir)
    old_config, new_config = os.path.join(old_dir, "config.json"), os.path.join(new_dir, "config.json")
    if os.path.exists(new_config) or not os.path.isfile(old_config):
        return False
    try:
        upgraded = config.pin_legacy_defaults(legacy.upgrade("config", config.read_object(old_config)))
        os.makedirs(new_dir, exist_ok=True)
        _bring_voice_library(old_dir, new_dir, upgraded)
        return _create_exclusive(new_config, upgraded)
    except (OSError, ValueError) as e:
        print(f"config migration from {old_dir} to {new_dir} failed: {type(e).__name__}: {e}", file=sys.stderr)
        return False
