from __future__ import annotations

import argparse
import json
import os
import re

from tacito import json_line
from tacito.cli_args import CommandParser, UsageError
from tacito.plugins import manifest, meeting_send

USAGE = "usage: tacito send <folder> --plugin NAME [--hook N]"
NUMBER = re.compile(r"\d+")


def _args(args: list[str]) -> argparse.Namespace:
    parser = CommandParser(USAGE)
    parser.add_argument("folder")
    parser.add_argument("--plugin", required=True)
    parser.add_argument("--hook", default="0")
    parsed = parser.parse_args(args)
    if not NUMBER.fullmatch(parsed.hook):
        raise UsageError(USAGE)
    return parsed


def main(args: list[str]) -> int:
    try:
        parsed = _args(args)
    except UsageError:
        print(json.dumps({"ok": False, "error": USAGE}))
        return 2
    try:
        out = meeting_send.request(os.path.abspath(parsed.folder), parsed.plugin, hook_index=int(parsed.hook))
    except (manifest.PluginError, OSError) as e:
        out = {"ok": False, "plugin": parsed.plugin, "error": json_line.error_text(str(e))}
    print(json.dumps(out, ensure_ascii=False))
    return 0 if out.get("ok") else 1
