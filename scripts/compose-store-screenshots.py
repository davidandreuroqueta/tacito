#!/usr/bin/env python3
from __future__ import annotations

import argparse
import html
import importlib
import importlib.util
import json
import math
import subprocess
import sys
import tempfile
from pathlib import Path
from string import Template

ROOT = Path(__file__).resolve().parent.parent
MOBILE = ROOT / "mobile"
STORE = MOBILE / "store"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
LANGUAGES = ("es", "en")
WIDTH = 1320
HEIGHT = 2868
PANELS = ("languages", "recording", "transcript", "lock", "yours", "summary", "search", "share")
SCREENS = ("recording.png", "lock.webp", "summary.png", "search.png", "share.png")
QUOTED_TURN = 3
WAVE_MIDDLE = 2397
WAVE_STEP = 59
WAVE_BAR = 23
WAVE_PINK_UNTIL = 3000


class Unpaintable(Exception):
    pass


def clock(seconds: int) -> str:
    return f"{seconds // 60}:{seconds % 60:02d}"


def wave() -> str:
    bars = []
    for index in range(WIDTH * len(PANELS) // WAVE_STEP + 1):
        left = index * WAVE_STEP
        height = 66 + 296 * abs(math.sin(index * 0.9) * math.sin(index * 0.23 + 1))
        color = "#ff2d55" if left < WAVE_PINK_UNTIL else "#ffffff"
        bars.append(
            f'<rect x="{left}" y="{WAVE_MIDDLE - height / 2:.1f}" width="{WAVE_BAR}" height="{height:.1f}" '
            f'rx="{WAVE_BAR / 2}" fill="{color}" opacity=".45"/>'
        )
    return "".join(bars)


def values(language: str) -> dict[str, str]:
    captions = json.loads((STORE / "captions.json").read_text(encoding="utf-8"))[language]
    said_at, said = json.loads((MOBILE / f"src/samples/{language}.json").read_text(encoding="utf-8"))["said"][
        QUOTED_TURN
    ]
    screens = {f"{Path(name).stem}Screen": (STORE / f"screens/{language}/{name}").as_uri() for name in SCREENS}
    texts = {**captions, "said": said, "saidAt": clock(said_at), "language": language}
    return {
        **{name: html.escape(text) for name, text in texts.items()},
        **screens,
        "icon": (MOBILE / "assets/icon.png").as_uri(),
        "wave": wave(),
    }


def page(language: str, panel: int) -> str:
    template = Template((STORE / "strip.html").read_text(encoding="utf-8"))
    return template.substitute(values(language), offset=str(panel * WIDTH))


def paint(chrome: str, markup: str, target: Path) -> None:
    with tempfile.TemporaryDirectory() as folder:
        source = Path(folder) / "strip.html"
        source.write_text(markup, encoding="utf-8")
        target.unlink(missing_ok=True)
        subprocess.run(
            [
                chrome,
                "--headless=new",
                "--disable-gpu",
                "--hide-scrollbars",
                "--allow-file-access-from-files",
                "--force-device-scale-factor=1",
                "--force-color-profile=srgb",
                f"--user-data-dir={folder}/profile",
                f"--window-size={WIDTH},{HEIGHT}",
                f"--screenshot={target}",
                source.as_uri(),
            ],
            capture_output=True,
            check=True,
            timeout=120,
        )
    if not target.exists():
        raise Unpaintable(f"Chrome painted nothing for {target.name}")


def shrink(target: Path) -> None:
    if importlib.util.find_spec("oxipng"):
        importlib.import_module("oxipng").optimize(target, level=5)


def compose(chrome: str, out: Path, language: str) -> None:
    folder = out / language
    folder.mkdir(parents=True, exist_ok=True)
    for index, name in enumerate(PANELS):
        target = folder / f"{language}-{index + 1}-{name}.png"
        paint(chrome, page(language, index), target.resolve())
        shrink(target)
        print(target)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Compose the App Store screenshots of the phone app")
    parser.add_argument("--out", type=Path, default=STORE / "app-store")
    parser.add_argument("--chrome", default=CHROME)
    parser.add_argument("--language", choices=LANGUAGES, action="append")
    options = parser.parse_args(argv)
    try:
        for language in options.language or LANGUAGES:
            compose(options.chrome, options.out, language)
    except (Unpaintable, subprocess.SubprocessError, OSError) as failure:
        print(failure, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
