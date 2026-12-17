from __future__ import annotations

from tacito import platforms
from tacito.platforms import System

INSTALL: dict[str, dict[System, str]] = {
    "ffmpeg": {
        System.MACOS: "install it with `brew install ffmpeg`",
        System.LINUX: "install the ffmpeg package of your distribution, for example `sudo apt install ffmpeg`",
        System.WINDOWS: "install it with `winget install Gyan.FFmpeg`",
    },
    "whisper-cli": {
        System.MACOS: "install it with `brew install whisper-cpp`",
        System.LINUX: "run `sudo apt install whisper.cpp` or put it in ~/.local/bin (docs/install-linux.md)",
        System.WINDOWS: "unzip a release of it in %LOCALAPPDATA%\\Programs\\whisper.cpp (docs/install-windows.md)",
    },
    "uv": {
        System.MACOS: "install it with `brew install uv`",
        System.LINUX: "install it with `pipx install uv` or `sudo snap install astral-uv --classic`",
        System.WINDOWS: "install it with `winget install astral-sh.uv`",
    },
}


def missing(tool: str) -> str:
    return f"{tool} not found: {INSTALL[tool][platforms.current()]}"
