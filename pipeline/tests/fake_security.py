import json
import os
import shlex
import shutil
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

GETPASS_MAX = 128
LINE_MAX = 4095
NOT_FOUND = 44


class FakeKeychain:
    def __init__(self, folder: str) -> None:
        self.items = Path(folder) / "items.json"
        self.calls = Path(folder) / "calls.jsonl"

    def values(self) -> dict[str, str]:
        return json.loads(self.items.read_text()) if self.items.exists() else {}

    def argv_seen(self) -> list[list[str]]:
        return [json.loads(x) for x in self.calls.read_text().splitlines()] if self.calls.exists() else []


def install(test: unittest.TestCase, *, keep_chars: int | None = None) -> FakeKeychain:
    folder = tempfile.mkdtemp(prefix="tacito-fake-keychain-")
    test.addCleanup(shutil.rmtree, folder, ignore_errors=True)
    binary = Path(folder) / "security"
    binary.write_text(f'#!/bin/sh\nexec "{sys.executable}" -I "{__file__}" "$@"\n')
    binary.chmod(binary.stat().st_mode | stat.S_IXUSR)
    env = {"PATH": f"{folder}{os.pathsep}{os.environ.get('PATH', '')}", "FAKE_KEYCHAIN": folder}
    if keep_chars is not None:
        env["FAKE_KEYCHAIN_KEEP"] = str(keep_chars)
    patch = mock.patch.dict(os.environ, env)
    patch.start()
    test.addCleanup(patch.stop)
    return FakeKeychain(folder)


def _option(args: list[str], flag: str) -> str:
    return args[args.index(flag) + 1] if flag in args else ""


def _item(args: list[str]) -> str:
    return f"{_option(args, '-s')}|{_option(args, '-a')}"


def _add(keychain: FakeKeychain, args: list[str]) -> int:
    value = sys.stdin.readline().rstrip("\n")[:GETPASS_MAX] if args[-1] == "-w" else _option(args, "-w")
    keep = os.environ.get("FAKE_KEYCHAIN_KEEP")
    values = keychain.values()
    values[_item(args)] = value[: int(keep)] if keep else value
    keychain.items.write_text(json.dumps(values))
    return 0


def _find(keychain: FakeKeychain, args: list[str]) -> int:
    values = keychain.values()
    if _item(args) not in values:
        return NOT_FOUND
    print(values[_item(args)] if args[-1] == "-w" else 'class: "genp"')
    return 0


def _delete(keychain: FakeKeychain, args: list[str]) -> int:
    values = keychain.values()
    if values.pop(_item(args), None) is None:
        return NOT_FOUND
    keychain.items.write_text(json.dumps(values))
    return 0


COMMANDS = {"add-generic-password": _add, "find-generic-password": _find, "delete-generic-password": _delete}


def _run(keychain: FakeKeychain, args: list[str]) -> int:
    return COMMANDS[args[0]](keychain, args[1:])


def _interactive(keychain: FakeKeychain) -> int:
    code = 0
    for line in sys.stdin:
        if line.strip():
            code = _run(keychain, shlex.split(line[:LINE_MAX]))
    return code


def main(argv: list[str]) -> int:
    keychain = FakeKeychain(os.environ["FAKE_KEYCHAIN"])
    with keychain.calls.open("a") as f:
        f.write(json.dumps(argv) + "\n")
    return _interactive(keychain) if argv == ["-i"] else _run(keychain, argv)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
