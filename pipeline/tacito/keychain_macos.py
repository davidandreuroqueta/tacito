from __future__ import annotations

import subprocess

import keyring.backend
import keyring.errors

from tacito.messages import message

KEYCHAIN_TIMEOUT_S = 10.0
KEYCHAIN_TIMED_OUT = -1
KEYCHAIN_NOT_FOUND = 44
MAX_INTERACTIVE_LINE_BYTES = 4000


def _security(args: list[str], *, stdin: str | None = None) -> subprocess.CompletedProcess[str]:
    try:
        return subprocess.run(
            ["security", *args],
            input=stdin,
            capture_output=True,
            text=True,
            encoding="utf-8",
            timeout=KEYCHAIN_TIMEOUT_S,
            start_new_session=True,
        )
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(["security"], KEYCHAIN_TIMED_OUT, "", "")


def _quoted(word: str) -> str:
    return '"' + word.replace("\\", "\\\\").replace('"', '\\"') + '"'


class SecurityCommandKeyring(keyring.backend.KeyringBackend):
    priority = 0.1

    def __init__(self) -> None:
        self.tool = "security"

    def get_password(self, service: str, username: str) -> str | None:
        result = _security(["find-generic-password", "-s", service, "-a", username, "-w"])
        return result.stdout.removesuffix("\n") if result.returncode == 0 else None

    def has_password(self, service: str, username: str) -> bool:
        return _security(["find-generic-password", "-s", service, "-a", username]).returncode == 0

    def set_password(self, service: str, username: str, password: str) -> None:
        words = ["add-generic-password", "-U", "-s", service, "-a", username, "-w", password]
        line = " ".join(_quoted(w) for w in words)
        if len(line.encode("utf-8")) > MAX_INTERACTIVE_LINE_BYTES:
            raise keyring.errors.PasswordSetError(message("value_too_long", store=message("store_macos")))
        if _security(["-i"], stdin=line + "\n").returncode != 0:
            raise keyring.errors.PasswordSetError(message("store_refused", store=message("store_macos"), detail=""))

    def delete_password(self, service: str, username: str) -> None:
        result = _security(["delete-generic-password", "-s", service, "-a", username])
        if result.returncode not in (0, KEYCHAIN_NOT_FOUND):
            refused = message("store_refused_to_delete", store=message("store_macos"), detail="")
            raise keyring.errors.KeyringError(refused)
