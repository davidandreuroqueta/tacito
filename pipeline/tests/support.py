import atexit
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

_TMP_DIR = os.path.realpath(tempfile.mkdtemp(prefix="tacito-test-config-"))
atexit.register(shutil.rmtree, _TMP_DIR, ignore_errors=True)

REAL_HOME = os.path.expanduser("~")
TMP_HOME = os.path.join(_TMP_DIR, "home")
os.makedirs(TMP_HOME)
os.environ["HOME"] = TMP_HOME
os.environ["USERPROFILE"] = TMP_HOME
for variable in ("APPDATA", "LOCALAPPDATA", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME"):
    os.environ.pop(variable, None)
os.environ["PYTHON_KEYRING_BACKEND"] = "keyring.backends.null.Keyring"

TMP_CONFIG = os.path.join(TMP_HOME, "config.json")
os.environ["TACITO_CONFIG"] = TMP_CONFIG

WINDOWS = sys.platform == "win32"


class ShebangPopen(subprocess.Popen):
    def __init__(self, args, *rest, **options) -> None:
        super().__init__(with_interpreter(args), *rest, **options)


def with_interpreter(args):
    try:
        with open(args[0], "rb") as f:
            is_script = f.read(2) == b"#!"
    except OSError:
        is_script = False
    return [sys.executable, "-X", "utf8", *args] if is_script else args


if WINDOWS:
    subprocess.Popen = ShebangPopen

IGNORES_PERMISSIONS = WINDOWS or os.geteuid() == 0


def assert_mode(test: unittest.TestCase, path: str, mode: int) -> None:
    if not WINDOWS:
        test.assertEqual(stat.S_IMODE(os.stat(path).st_mode), mode)


SAMPLES_DIR = Path(__file__).resolve().parents[2] / "Tests" / "ContractSamples"


def sample(name: str):
    with open(SAMPLES_DIR / f"{name}.json", encoding="utf-8") as f:
        return json.load(f)


def key_paths(doc) -> set[str]:
    paths: set[str] = set()

    def walk(node, prefix: str) -> None:
        if isinstance(node, dict):
            for key, value in node.items():
                path = f"{prefix}.{key}" if prefix else key
                paths.add(path)
                walk(value, path)
        elif isinstance(node, list):
            for item in node:
                walk(item, f"{prefix}[]")

    walk(doc, "")
    return paths


class IsolatedCase(unittest.TestCase):
    def setUp(self) -> None:
        super().setUp()
        isolated = os.environ.get("HOME") == TMP_HOME and os.environ.get("TACITO_CONFIG") == TMP_CONFIG
        self.assertTrue(isolated, "a test must run with the temporary HOME and TACITO_CONFIG of support")


def exits_within(pid: int, timeout: float) -> bool:
    from tacito import processes

    deadline = time.monotonic() + timeout
    while not processes.is_gone(pid):
        if time.monotonic() > deadline:
            return False
        time.sleep(0.02)
    return True


def pid_written_to(path: str, timeout: float = 30.0) -> int:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                pid = f.read()
            if pid:
                return int(pid)
        time.sleep(0.02)
    raise AssertionError(f"nothing was written to {path}")


def use_config(test: unittest.TestCase, overrides: dict) -> None:
    from tacito import config

    config.replace(config.merged(config.DEFAULTS, overrides))
    test.addCleanup(config.reset)
