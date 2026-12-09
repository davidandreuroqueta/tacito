from __future__ import annotations

import copy
import json
from pathlib import Path
from typing import TypeVar

from tacito.json_types import JsonList, JsonObject

TABLE: JsonObject = json.loads((Path(__file__).parent / "legacy_keys.json").read_text(encoding="utf-8"))
FILE_NAMES: dict[str, str] = TABLE["files"]
OLDER_FILES: dict[str, str] = TABLE["older_files"]

_ITEMS, _VALUES = "[]", "{}"
Doc = TypeVar("Doc")


def _steps(path: str) -> list[str]:
    steps: list[str] = []
    for part in path.split("."):
        while part.endswith(_ITEMS) and part != _ITEMS:
            part = part[: -len(_ITEMS)]
            steps.append(part)
            part = _ITEMS
        steps.append(part)
    return [s for s in steps if s]


def _children(node: object, step: str, renamed: str | None) -> JsonList:
    if step == _ITEMS:
        return node if isinstance(node, list) else []
    if not isinstance(node, dict):
        return []
    if step == _VALUES:
        return list(node.values())
    return [node[key] for key in (step, renamed) if key is not None and key in node]


def _parents(doc: object, steps: list[str], rename: dict[str, str]) -> JsonList:
    nodes, walked = [doc], ""
    for step in steps[:-1]:
        walked = walked + step if step == _ITEMS else f"{walked}.{step}".lstrip(".")
        nodes = [child for node in nodes for child in _children(node, step, rename.get(walked))]
    return nodes


def _legacy_links(task: object) -> None:
    if not isinstance(task, dict) or not ("linear" in task or "linear_url" in task):
        return
    ref, url = task.pop("linear", None), task.pop("linear_url", None)
    links = task.get("links")
    if not isinstance(links, dict):
        links = task["links"] = {}
    if "linear" not in links and (ref or url):
        links["linear"] = {k: v for k, v in (("ref", ref), ("url", url)) if v}


def _legacy_link_conflict(task: object) -> bool:
    if not isinstance(task, dict) or not isinstance(task.get("links"), dict) or "linear" not in task["links"]:
        return False
    old = {k: v for k, v in (("ref", task.get("linear")), ("url", task.get("linear_url"))) if v}
    return bool(old) and old != task["links"]["linear"]


def has_conflict(kind: str, doc: object) -> bool:
    rename: dict[str, str] = TABLE["kinds"][kind]["rename"]
    for path, new in rename.items():
        steps = _steps(path)
        for parent in _parents(doc, steps, rename):
            if isinstance(parent, dict) and steps[-1] in parent and new in parent and parent[steps[-1]] != parent[new]:
                return True
    if kind == "summary" and isinstance(doc, dict):
        tasks = [doc[key] for key in ("tareas", "tasks") if isinstance(doc.get(key), list)]
        return any(_legacy_link_conflict(task) for found in tasks for task in found)
    return False


def _map_values(parent: JsonObject, keys: tuple[str, str | None], mapping: dict[str, str]) -> None:
    for key in keys:
        if key in parent and isinstance(parent[key], str):
            parent[key] = mapping.get(parent[key], parent[key])


def _upgrade_values(out: object, table: JsonObject, rename: dict[str, str]) -> None:
    for path, mapping in table["values"].items():
        steps = _steps(path)
        for parent in _parents(out, steps, rename):
            if isinstance(parent, dict):
                _map_values(parent, (steps[-1], rename.get(path)), mapping)


def _rename_keys(out: object, rename: dict[str, str]) -> None:
    for path in sorted(rename, key=lambda p: len(_steps(p)), reverse=True):
        steps = _steps(path)
        for parent in _parents(out, steps, rename):
            if isinstance(parent, dict) and steps[-1] in parent:
                value = parent.pop(steps[-1])
                parent.setdefault(rename[path], value)


def upgrade(kind: str, doc: Doc) -> Doc:
    table = TABLE["kinds"][kind]
    rename: dict[str, str] = table["rename"]
    out = copy.deepcopy(doc)
    _upgrade_values(out, table, rename)
    _rename_keys(out, rename)
    if kind == "meta" and isinstance(out, dict) and out.get("version") == 2:
        out["version"] = 3
    if kind == "summary" and isinstance(out, dict) and isinstance(out.get("tasks"), list):
        for task in out["tasks"]:
            _legacy_links(task)
    return out
