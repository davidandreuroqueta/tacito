from __future__ import annotations

import os
import platform
import shutil
import sys
from enum import StrEnum


class System(StrEnum):
    MACOS = "macos"
    LINUX = "linux"
    WINDOWS = "windows"


SYSTEM_OF_PLATFORM = {"darwin": System.MACOS, "win32": System.WINDOWS}
MACOS_TOOL_DIRS = ("/opt/homebrew/bin", "/usr/local/bin", "~/.local/bin")
LINUX_TOOL_DIRS = ("~/.local/bin", "/usr/local/bin", "/usr/bin", "/snap/bin")
WINDOWS_TOOL_DIRS = ("~/.local/bin", "~/scoop/shims")
WINDOWS_PROGRAMS = (("Microsoft", "WinGet", "Links"), ("Programs", "whisper.cpp", "Release"))


def current() -> System:
    return SYSTEM_OF_PLATFORM.get(sys.platform, System.LINUX)


def is_apple_silicon() -> bool:
    return current() is System.MACOS and platform.machine() == "arm64"


def _from_env(variable: str, fallback: str) -> str:
    value = os.environ.get(variable, "")
    return value if os.path.isabs(value) else fallback


def _windows_dir(variable: str, fallback: str, *parts: str) -> str:
    return os.path.normpath(os.path.join(_from_env(variable, fallback), *parts))


def config_dir() -> str:
    if current() is System.WINDOWS:
        return _windows_dir("APPDATA", "~/AppData/Roaming", "Tacito")
    if current() is System.LINUX:
        return _from_env("XDG_CONFIG_HOME", "~/.config") + "/tacito"
    return "~/.config/tacito"


def data_dir() -> str:
    if current() is System.WINDOWS:
        return _windows_dir("LOCALAPPDATA", "~/AppData/Local", "Tacito")
    if current() is System.LINUX:
        return _from_env("XDG_DATA_HOME", "~/.local/share") + "/tacito"
    return "~/Library/Application Support/Tacito"


def cache_dir() -> str:
    if current() is System.WINDOWS:
        return _windows_dir("LOCALAPPDATA", "~/AppData/Local", "Tacito", "Cache")
    if current() is System.LINUX:
        return _from_env("XDG_CACHE_HOME", "~/.cache") + "/tacito"
    return "~/Library/Caches/Tacito"


def other_apps_dir() -> str:
    if current() is System.WINDOWS:
        return _windows_dir("APPDATA", "~/AppData/Roaming")
    if current() is System.LINUX:
        return _from_env("XDG_CONFIG_HOME", "~/.config")
    return "~/Library/Application Support"


def tool_dirs() -> tuple[str, ...]:
    if current() is System.MACOS:
        return MACOS_TOOL_DIRS
    if current() is System.LINUX:
        return LINUX_TOOL_DIRS
    return (*WINDOWS_TOOL_DIRS, *(_windows_dir("LOCALAPPDATA", "~/AppData/Local", *d) for d in WINDOWS_PROGRAMS))


def find_tool(name: str) -> str | None:
    searched = os.pathsep.join(os.path.expanduser(d) for d in tool_dirs())
    return shutil.which(name) or shutil.which(name, path=searched)


def tool(name: str) -> str:
    return find_tool(name) or name


def secret_store_name() -> str:
    return {
        System.MACOS: "Keychain",
        System.LINUX: "system keyring",
        System.WINDOWS: "Windows Credential Manager",
    }[current()]


def account() -> str:
    return os.environ.get("USERNAME" if current() is System.WINDOWS else "USER", "")


def use_utf8_streams() -> None:
    for stream in (sys.stdin, sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if reconfigure is None:
            continue
        if stream is sys.stdin:
            reconfigure(encoding="utf-8")
        else:
            reconfigure(encoding="utf-8", newline="\n")
