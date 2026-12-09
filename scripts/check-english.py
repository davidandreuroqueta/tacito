#!/usr/bin/env python3
from __future__ import annotations

import argparse
import sys

from english_check.inspection import files_under, inspect, inspect_literals, name_problems


def parse(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Flag Spanish words in source files: exit status 1 and file:line: word lines when any is found."
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--definitions", action="store_true", help="only lines that declare names, without literals")
    mode.add_argument("--literals", action="store_true", help="only string literals and log messages (Swift, Python)")
    mode.add_argument("--names", action="store_true", help="only file names; `-` reads the list from stdin")
    parser.add_argument("paths", nargs="+")
    return parser.parse_args(argv)


def problems_of(args: argparse.Namespace) -> list[str]:
    if args.names:
        names = sys.stdin.read().split("\n") if args.paths == ["-"] else args.paths
        return [p for n in names if n for p in name_problems(n)]
    if args.literals:
        return [p for arg in args.paths for f in files_under(arg) for p in inspect_literals(f)]
    return [p for arg in args.paths for f in files_under(arg) for p in inspect(f, args.definitions)]


def main(argv: list[str]) -> int:
    problems = problems_of(parse(argv))
    print("\n".join(problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
