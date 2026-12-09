from __future__ import annotations

import contextlib
import os
from collections.abc import Iterator

from tacito import config, files, legacy, storage
from tacito.json_types import JsonObject

People = dict[str, list[JsonObject]]


def library_path() -> str:
    return os.path.expanduser(str(config.current()["voices"]["library"]))


def _library_to_read() -> str:
    path = library_path()
    legacy_path = os.path.expanduser(f"{config.LEGACY_CONFIG_DIR}/{legacy.FILE_NAMES['voices.json']}")
    is_default = config.current()["voices"]["library"] == config.DEFAULTS["voices"]["library"]
    return legacy_path if is_default and not os.path.exists(path) and os.path.isfile(legacy_path) else path


def read_library() -> JsonObject:
    library = legacy.upgrade("voice_library", storage.read_json(_library_to_read(), None))
    if isinstance(library, dict) and isinstance(library.get("people"), dict):
        return library
    return {"version": 1, "people": {}}


def save_library(library: JsonObject) -> None:
    path = library_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    files.write_json_atomic(path, library)


@contextlib.contextmanager
def updating_library() -> Iterator[JsonObject]:
    path = library_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with files.file_lock(path + ".lock"):
        library = read_library()
        yield library
        save_library(library)


def forget(people: People, meeting: str, voice: str) -> None:
    for n in list(people):
        people[n] = [h for h in people[n] if not (h.get("meeting") == meeting and h.get("voice") == voice)]
        if not people[n]:
            del people[n]


def learn(people: People, name: str, sample: JsonObject) -> None:
    embeddings = people.setdefault(name, [])
    embeddings.append(sample)
    people[name] = embeddings[-config.current()["voices"]["embeddings_per_person"] :]


def _repointed(sample: JsonObject, meeting: str, new_id: dict[str, str]) -> JsonObject | None:
    if sample.get("meeting") != meeting:
        return sample
    if sample.get("voice") not in new_id:
        return None
    return dict(sample, voice=new_id[sample["voice"]])


def repoint(people: People, meeting: str, new_id: dict[str, str]) -> None:
    for n in list(people):
        kept = [h for sample in people[n] if (h := _repointed(sample, meeting, new_id)) is not None]
        if kept:
            people[n] = kept
        else:
            del people[n]
