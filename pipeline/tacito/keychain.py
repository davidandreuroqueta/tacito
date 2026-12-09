from __future__ import annotations

import os
import subprocess

KEYCHAIN_TIMEOUT_S = 10.0
KEYCHAIN_TIMED_OUT = -1
KEYCHAIN_NOT_FOUND = 44
MAX_INTERACTIVE_LINE_BYTES = 4000


class KeychainError(RuntimeError):
    pass


def _account() -> str:
    return os.environ.get("USER", "")


def _security(args: list[str], *, stdin: str | None = None) -> subprocess.CompletedProcess[str]:
    try:
        return subprocess.run(
            ["security", *args],
            input=stdin,
            capture_output=True,
            text=True,
            timeout=KEYCHAIN_TIMEOUT_S,
            start_new_session=True,
        )
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(["security"], KEYCHAIN_TIMED_OUT, "", "")


def _quoted(word: str) -> str:
    return '"' + word.replace("\\", "\\\\").replace('"', '\\"') + '"'


def find(service: str) -> str | None:
    result = _security(["find-generic-password", "-s", service, "-a", _account(), "-w"])
    value = result.stdout.removesuffix("\n")
    return value if result.returncode == 0 and value.strip() else None


def store(service: str, value: str) -> None:
    if any(char in value for char in "\r\n\0"):
        raise KeychainError("the value must be one line")
    words = ["add-generic-password", "-U", "-s", service, "-a", _account(), "-w", value]
    line = " ".join(_quoted(w) for w in words)
    if len(line.encode("utf-8")) > MAX_INTERACTIVE_LINE_BYTES:
        raise KeychainError("the value is too long for the Keychain command line")
    stored = _security(["-i"], stdin=line + "\n")
    if stored.returncode != 0:
        raise KeychainError("the Keychain refused the value")
    if find(service) != value:
        raise KeychainError("the Keychain kept a different value than the one given")


def delete(service: str) -> None:
    result = _security(["delete-generic-password", "-s", service, "-a", _account()])
    if result.returncode not in (0, KEYCHAIN_NOT_FOUND):
        raise KeychainError("the Keychain refused to delete the value")
