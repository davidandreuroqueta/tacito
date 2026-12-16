from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parent.parent
SHIPPED = ("pipeline", "plugins", "config.example.json", "LICENSE")
LEFT_OUT = {"tests"}
WINDOW_PROGRAM = "tacito-window"


def shipped(tracked: list[str]) -> list[str]:
    return [name for name in tracked if not LEFT_OUT.intersection(PurePosixPath(name).parts)]


def tracked_files(root: Path) -> list[str]:
    listed = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z", "--", *SHIPPED], check=True, capture_output=True, text=True
    )
    return [name for name in listed.stdout.split("\0") if name]


def host_triple() -> str:
    answer = subprocess.run(["rustc", "-vV"], check=True, capture_output=True, text=True)
    return next(line.removeprefix("host: ") for line in answer.stdout.splitlines() if line.startswith("host: "))


def stage(root: Path, built: Path, target: Path, triple: str) -> int:
    files = shipped(tracked_files(root))
    if target.exists():
        shutil.rmtree(target)
    for name in files:
        copy = target / "resources" / name
        copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(root / name, copy)
        copy.chmod(0o755 if (root / name).stat().st_mode & 0o100 else 0o644)
    suffix = ".exe" if "windows" in triple else ""
    shutil.copy2(built / f"{WINDOW_PROGRAM}{suffix}", target / f"{WINDOW_PROGRAM}-{triple}{suffix}")
    return len(files)


def main() -> int:
    parser = argparse.ArgumentParser(description="Gather what the Linux and Windows packages of Tácito carry.")
    parser.add_argument("--triple", help="the Rust target the binaries were built for")
    chosen = parser.parse_args()
    desktop = ROOT / "desktop" / "target"
    triple = chosen.triple or host_triple()
    count = stage(ROOT, desktop / "release", desktop / "package", triple)
    sys.stdout.write(f"{count} files and the window program for {triple} in {desktop / 'package'}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
