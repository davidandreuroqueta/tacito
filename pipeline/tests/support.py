import atexit
import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path

_TMP_DIR = os.path.realpath(tempfile.mkdtemp(prefix="tacito-test-config-"))
atexit.register(shutil.rmtree, _TMP_DIR, ignore_errors=True)

TMP_HOME = os.path.join(_TMP_DIR, "home")
os.makedirs(TMP_HOME)
os.environ["HOME"] = TMP_HOME

TMP_CONFIG = os.path.join(TMP_HOME, "config.json")
os.environ["TACITO_CONFIG"] = TMP_CONFIG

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


def use_config(test: unittest.TestCase, overrides: dict) -> None:
    from tacito import config

    config.replace(config.merged(config.DEFAULTS, overrides))
    test.addCleanup(config.reset)
