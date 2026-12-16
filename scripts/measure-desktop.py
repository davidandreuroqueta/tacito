from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable, Mapping
from pathlib import Path

from desktop_usage.processes import Usage, family, processes, usage

ROOT = Path(__file__).resolve().parent.parent
RELEASE = ROOT / "desktop" / "target" / "release"
SUFFIX = ".exe" if sys.platform == "win32" else ""
MEGABYTE = 1024 * 1024
MOST_IDLE_MEMORY = 40 * MEGABYTE
MOST_IDLE_CPU = 0.1
SETTLE = 8.0
QUIT_LIMIT = 15.0
PACKAGES = ("*.deb", "tacito*.AppImage", "*-setup.exe")


def isolated(home: Path, environment: Mapping[str, str]) -> dict[str, str]:
    folders = {
        "HOME": home,
        "USERPROFILE": home,
        "XDG_CONFIG_HOME": home / "config",
        "XDG_DATA_HOME": home / "data",
        "APPDATA": home / "config",
        "LOCALAPPDATA": home / "data",
        "TACITO_CONFIG": home / "config.json",
    }
    return dict(environment) | {name: str(folder) for name, folder in folders.items()}


def skip_the_welcome(home: Path) -> None:
    for name in ("tacito", "Tacito"):
        folder = home / "data" / name
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "preferences.json").write_text(json.dumps({"shown_before": True}), encoding="utf-8")


def table(title: str, rows: list[Usage]) -> str:
    total = Usage(
        "total",
        sum(row.memory for row in rows),
        sum(row.shared_fairly for row in rows),
        sum(row.cpu_percent for row in rows),
    )
    lines = [f"### {title}", "", "| Process | RSS (MB) | PSS (MB) | CPU (% of one core) |", "|---|---:|---:|---:|"]
    lines += [
        f"| {row.name} | {row.memory / MEGABYTE:.1f} | {row.shared_fairly / MEGABYTE:.1f} | {row.cpu_percent:.2f} |"
        for row in [*rows, total]
    ]
    return "\n".join(lines) + "\n"


def sizes(program: Path, packages: Path) -> str:
    binaries = [program, program.with_name(f"tacito-window{SUFFIX}")]
    installers = sorted(path for pattern in PACKAGES for path in packages.rglob(pattern))
    lines = ["### Sizes", "", "| File | MB |", "|---|---:|"]
    files = [path for path in [*binaries, *installers] if path.is_file()]
    lines += [f"| {path.name} | {path.stat().st_size / MEGABYTE:.1f} |" for path in files]
    return "\n".join(lines) + "\n"


def measure(root: int, seconds: float, sleep: Callable[[float], None] = time.sleep) -> list[Usage]:
    before = family(processes(), root)
    sleep(seconds)
    return usage(before, family(processes(), root), seconds)


def problems(idle: list[Usage]) -> list[str]:
    found = []
    if len(idle) != 1:
        found.append(f"{len(idle)} processes are alive with no window open")
    if sum(row.memory for row in idle) > MOST_IDLE_MEMORY:
        found.append(f"the app at rest takes more than {MOST_IDLE_MEMORY // MEGABYTE} MB")
    if sum(row.cpu_percent for row in idle) > MOST_IDLE_CPU:
        found.append(f"the app at rest uses more than {MOST_IDLE_CPU} % of a core")
    return found


def measure_new_app(program: Path, seconds: float, with_windows: bool) -> list[str]:
    with tempfile.TemporaryDirectory(prefix="measure-tacito-", ignore_cleanup_errors=True) as folder:
        environment = isolated(Path(folder), os.environ)
        skip_the_welcome(Path(folder))
        app = subprocess.Popen([program, "--background"], env=environment)
        try:
            time.sleep(SETTLE)
            idle = measure(app.pid, seconds)
            sys.stdout.write(table("At rest", idle) + "\n")
            for title, order in [("Main window", []), ("Main window and notes", ["--notes"])] if with_windows else []:
                subprocess.run([program, *order], env=environment, check=True, timeout=QUIT_LIMIT)
                time.sleep(SETTLE)
                sys.stdout.write(table(title, measure(app.pid, seconds)) + "\n")
            subprocess.run([program, "--quit"], env=environment, check=True, timeout=QUIT_LIMIT)
            app.wait(QUIT_LIMIT)
        finally:
            app.kill()
    return problems(idle)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Measure the memory, CPU and sizes of the Linux and Windows app. On Linux run it inside "
        "dbus-run-session, so it does not talk to the app you are using."
    )
    parser.add_argument("--program", type=Path, default=RELEASE / f"tacito{SUFFIX}")
    parser.add_argument("--packages", type=Path, default=RELEASE / "bundle")
    parser.add_argument("--seconds", type=float, default=20)
    parser.add_argument("--windows", action="store_true", help="also open the main window and the notes")
    parser.add_argument("--attach", type=int, metavar="PID", help="measure a running app, for example while it records")
    chosen = parser.parse_args()
    if chosen.attach:
        sys.stdout.write(table(f"Process {chosen.attach}", measure(chosen.attach, chosen.seconds)))
        return 0
    found = measure_new_app(chosen.program, chosen.seconds, chosen.windows)
    sys.stdout.write(sizes(chosen.program, chosen.packages))
    for problem in found:
        sys.stderr.write(f"measure-desktop.py: {problem}\n")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
