from __future__ import annotations

import os
import sys
from collections.abc import Callable

from tacito import after, email_draft, json_line, storage
from tacito.cli_args import CommandParser, glue_values
from tacito.json_types import JsonObject

AFTER_USAGE = "after <folder>"
TASK_USAGE = "task <folder> <id> --done true|false [--text T]"
EMAIL_USAGE = "email <folder>"


def folder_of(folder: str | None, usage: str) -> str:
    if not folder or not os.path.isfile(os.path.join(folder, "meta.json")):
        raise ValueError(f"usage: {usage} (and the folder must have meta.json)")
    return os.path.abspath(folder)


def _folder_argument(args: list[str], usage: str) -> str:
    parser = CommandParser(usage)
    parser.add_argument("folder", nargs="?")
    parsed, _ = parser.parse_known_args(args)
    return folder_of(parsed.folder, usage)


def cmd_after(args: list[str]) -> JsonObject:
    folder = _folder_argument(args, AFTER_USAGE)
    summary = after.generate_after(folder, storage.read_meta(folder))
    return {
        "ok": True,
        "folder": folder,
        "template": summary["template"],
        "sections": len(summary["sections"]),
        "tasks": len(summary["tasks"]),
        "untouched_goals": len(summary["untouched_goals"]),
    }


def cmd_task(args: list[str]) -> JsonObject:
    parser = CommandParser(TASK_USAGE)
    parser.add_argument("folder")
    parser.add_argument("id")
    parser.add_argument("--done", choices=("true", "false"), required=True)
    parser.add_argument("--text")
    parsed = parser.parse_args(glue_values(args, ("--done", "--text")))
    if not parsed.id.isdigit():
        raise ValueError(f"usage: {TASK_USAGE}")
    folder = folder_of(parsed.folder, TASK_USAGE)
    task = after.mark_task(folder, int(parsed.id), parsed.done == "true", text=parsed.text)
    return {"ok": True, "task": task}


def cmd_email(args: list[str]) -> JsonObject:
    return email_draft.draft_email(_folder_argument(args, EMAIL_USAGE))


AFTER_COMMANDS: dict[str, Callable[[list[str]], JsonObject]] = {
    "after": cmd_after,
    "task": cmd_task,
    "email": cmd_email,
}


def main_after(command: str, args: list[str]) -> int:
    result = json_line.answer(lambda: AFTER_COMMANDS[command](args), sys.stdout)
    return 0 if result is not None and result.get("ok") else 1
