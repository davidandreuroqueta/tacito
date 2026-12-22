from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass
from typing import NoReturn

FROM_INPUT = "-"
MAX_INPUT = 100_000


class UsageError(ValueError):
    pass


class CommandParser(argparse.ArgumentParser):
    def __init__(self, usage: str) -> None:
        super().__init__(prog="tacito", usage=usage, add_help=False, allow_abbrev=False)
        self.usage_line = usage

    def error(self, message: str) -> NoReturn:
        raise UsageError(f"usage: {self.usage_line}")


def text_or_input(value: str) -> str:
    return sys.stdin.read(MAX_INPUT) if value == FROM_INPUT else value


def glue_values(args: list[str], names: tuple[str, ...]) -> list[str]:
    out: list[str] = []
    i = 0
    while i < len(args):
        if args[i] in names and i + 1 < len(args):
            out.append(f"{args[i]}={args[i + 1]}")
            i += 2
        else:
            out.append(args[i])
            i += 1
    return out


@dataclass(frozen=True)
class CommonFlags:
    rest: list[str]
    as_json: bool
    limit: int


_COMMON = CommandParser("-n N")
_COMMON.add_argument("--json", action="store_true")
_COMMON.add_argument("-n", dest="limit", type=int, default=20)


def common_flags(args: list[str]) -> CommonFlags:
    parsed, rest = _COMMON.parse_known_args(args)
    return CommonFlags(rest, parsed.json, parsed.limit)
