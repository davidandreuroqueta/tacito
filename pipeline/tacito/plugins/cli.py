from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections.abc import Callable

from tacito import config, json_line
from tacito.cli_args import CommandParser, UsageError
from tacito.json_types import JsonObject
from tacito.plugins import gallery, listing, manifest, state, tasks, trial

USAGE = (
    "usage: tacito plugins list [--json] | catalog [--json] | install <name> | uninstall <name> | "
    "enable <name> [--hash H] | disable <name> | "
    "config <name> <KEY> [--unset] | test <name> <event> [--meeting DIR]"
)
TASKS_USAGE = "usage: tacito tasks send <folder> --plugin NAME [--hook N] [--ids 1,2]"
JSON_FLAG = "--json"
NUMBER = re.compile(r"\d+")
NUMBERS = re.compile(r"\d+(,\d+)*")


class CliError(Exception):
    def __init__(self, message: str, *, code: int = 1, extra: JsonObject | None = None) -> None:
        super().__init__(message)
        self.code, self.extra = code, extra or {}


def _emit(out: JsonObject, code: int) -> int:
    print(json.dumps(out, ensure_ascii=False))
    return code


def _plugins_dir() -> str:
    plugins_dir: str = config.current()["plugins"]["dir"]
    return plugins_dir


def _find(name: str) -> manifest.Plugin:
    plugin = next((p for p in manifest.discover(_plugins_dir())[0] if p.name == name), None)
    if plugin is None:
        raise CliError(f"unknown plugin {name}")
    return plugin


def cmd_list(args: argparse.Namespace) -> JsonObject:
    plugins, errors = manifest.discover(_plugins_dir())
    base = os.path.expanduser(_plugins_dir())
    bundled = gallery.bundled_names()
    return {
        "ok": True,
        "sdk": listing.sdk_installed(),
        "plugins": [listing.describe(p, bundled) for p in plugins],
        "invalid": [{"dir": os.path.join(base, name), "error": e} for name, e in errors.items()],
    }


def cmd_enable(args: argparse.Namespace) -> JsonObject:
    p = _find(args.name)
    if args.hash is None:
        raise CliError("review the approval and pass --hash", extra={"approval": listing.describe(p)})
    try:
        state.enable(p, args.hash)
    except manifest.PluginError as e:
        raise CliError(str(e), extra={"approval": listing.describe(p)}) from None
    return {"ok": True, "name": p.name, "status": state.Status.ENABLED}


def cmd_disable(args: argparse.Namespace) -> JsonObject:
    state.disable(args.name)
    return {"ok": True, "name": args.name, "status": state.Status.DISABLED}


def cmd_config(args: argparse.Namespace) -> JsonObject:
    value = None if args.unset else sys.stdin.readline().rstrip("\r\n")
    if value == "":
        raise CliError("pass the value as one line on stdin, or --unset")
    state.set_config(_find(args.name), args.key, value)
    return {"ok": True}


def cmd_test(args: argparse.Namespace) -> JsonObject:
    if args.event not in manifest.EVENTS:
        raise CliError(f"unknown event {args.event}")
    p = _find(args.name)
    if state.status(p) != state.Status.ENABLED:
        raise CliError(f"plugin {args.name} is not enabled")
    try:
        return trial.run(p, manifest.Event(args.event), meeting_dir=args.meeting)
    except trial.TrialError as e:
        raise CliError(str(e)) from None


Command = Callable[[argparse.Namespace], JsonObject]
COMMANDS: dict[str, Command] = {
    "list": cmd_list,
    "catalog": lambda args: gallery.catalog(),
    "install": lambda args: gallery.install(args.name),
    "uninstall": lambda args: gallery.uninstall(args.name),
    "enable": cmd_enable,
    "disable": cmd_disable,
    "config": cmd_config,
    "test": cmd_test,
}
SUBCOMMAND_ARGUMENTS: dict[str, tuple[str, ...]] = {
    "list": (),
    "catalog": (),
    "install": ("name",),
    "uninstall": ("name",),
    "enable": ("name", "--hash"),
    "disable": ("name",),
    "config": ("name", "key", "--unset"),
    "test": ("name", "event", "--meeting"),
}
FLAGS = frozenset({"--unset"})


def _subcommand_parser(command: str) -> CommandParser:
    parser = CommandParser(USAGE)
    for name in SUBCOMMAND_ARGUMENTS[command]:
        if name.startswith("--"):
            parser.add_argument(name, action="store_true" if name in FLAGS else "store")
        else:
            parser.add_argument(name)
    return parser


def _plugins_args(args: list[str]) -> argparse.Namespace:
    words = [a for a in args if a != JSON_FLAG]
    if not words or words[0] not in COMMANDS:
        raise UsageError(USAGE)
    parsed, _ = _subcommand_parser(words[0]).parse_known_args(words[1:])
    parsed.command = words[0]
    return parsed


def main_plugins(args: list[str]) -> int:
    try:
        parsed = _plugins_args(args)
    except UsageError:
        return _emit({"ok": False, "error": USAGE}, 2)
    try:
        out = COMMANDS[parsed.command](parsed)
    except CliError as e:
        return _emit({"ok": False, "error": str(e), **e.extra}, e.code)
    except (manifest.PluginError, OSError) as e:
        return _emit({"ok": False, "error": json_line.error_text(str(e))}, 1)
    return _emit(out, 0 if out.get("ok") else 1)


def _tasks_parser() -> CommandParser:
    parser = CommandParser(TASKS_USAGE)
    parser.add_argument("action", choices=["send"])
    parser.add_argument("folder")
    parser.add_argument("--plugin", required=True)
    parser.add_argument("--hook", default="0")
    parser.add_argument("--ids")
    return parser


def _tasks_args(args: list[str]) -> argparse.Namespace:
    parsed = _tasks_parser().parse_args(args)
    valid_ids = parsed.ids is None or NUMBERS.fullmatch(parsed.ids)
    if not NUMBER.fullmatch(parsed.hook) or not valid_ids:
        raise UsageError(TASKS_USAGE)
    if not os.path.isfile(os.path.join(parsed.folder, "meta.json")):
        raise UsageError(TASKS_USAGE)
    return parsed


def main_tasks(args: list[str]) -> int:
    try:
        parsed = _tasks_args(args)
    except UsageError:
        return _emit({"ok": False, "error": TASKS_USAGE}, 2)
    ids = [int(x) for x in parsed.ids.split(",")] if parsed.ids is not None else None
    try:
        out = tasks.send_tasks(os.path.abspath(parsed.folder), parsed.plugin, hook_index=int(parsed.hook), ids=ids)
    except (manifest.PluginError, OSError) as e:
        out = {"ok": False, "error": json_line.error_text(str(e))}
    return _emit(out, 0 if out.get("ok") else 1)
