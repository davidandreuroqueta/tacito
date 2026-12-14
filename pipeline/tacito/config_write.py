from __future__ import annotations

import os
import shutil
from collections.abc import Callable

from tacito import config, files
from tacito.json_types import JsonObject

Change = Callable[[JsonObject], bool]


def _refuse_hidden_legacy_config(path: str) -> None:
    legacy_config = os.path.join(os.path.expanduser(config.LEGACY_CONFIG_DIR), "config.json")
    if not os.environ.get("TACITO_CONFIG") and os.path.isfile(legacy_config):
        raise ValueError(f"{path} does not exist yet and the old config would stop being read: open the app first")


def _write(path: str, doc: JsonObject) -> None:
    if os.path.exists(path):
        shutil.copy2(path, path + ".bak")
    files.write_text_atomic(path, files.json_text(doc, indent=2) + "\n")


def edit(change: Change) -> bool:
    path = config.config_path()
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with files.file_lock(path + ".lock"):
        exists = os.path.exists(path)
        if not exists:
            _refuse_hidden_legacy_config(path)
        doc = config.read_object(path) if exists else {}
        changed = change(doc)
        if changed:
            _write(path, doc)
    config.reset()
    return changed
