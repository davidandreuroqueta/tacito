import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

import support
from test_llm import LLMBase

from tacito import config

RESPONSE = json.dumps(
    {
        "objetivos_tocados": [],
        "secciones": [
            {"titulo": "Estado", "puntos": [{"texto": "Revisamos la web", "nota": None, "minuto": "00:00:12"}]}
        ],
        "tareas": [
            {"texto": "Revisar la portada", "responsable": "Bob Chen", "fecha": "2026-12-05", "minuto": "00:00:40"}
        ],
    }
)


def write_config(directory: str, values: dict) -> str:
    path = os.path.join(directory, "config.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(values, f)
    return path


class EntrypointTests(LLMBase):
    def setUp(self):
        super().setUp()
        self.base = tempfile.mkdtemp(prefix="tacito-entrypoint-")

    def tearDown(self):
        shutil.rmtree(self.base, ignore_errors=True)
        super().tearDown()

    def run_module(self, config: str, *args: str):
        return subprocess.run(
            [sys.executable, "-I", "-m", "tacito", *args],
            env={**os.environ, "TACITO_CONFIG": config},
            capture_output=True,
            text=True,
        )

    def test_module_runs_as_main(self):
        cfg = write_config(self.base, {"meetings_dir": self.base})
        r = self.run_module(cfg, "pending", "--json")
        self.assertEqual((r.returncode, r.stdout.strip()), (0, "[]"))

    def test_only_the_user_can_read_what_it_writes(self):
        meetings = os.path.join(self.base, "chosen", "meetings")
        cfg = write_config(self.base, {"meetings_dir": meetings})
        before = os.umask(0o022)
        self.addCleanup(os.umask, before)
        self.assertEqual(self.run_module(cfg, "index").returncode, 0)
        support.assert_mode(self, meetings, 0o700)
        support.assert_mode(self, os.path.join(meetings, "index.sqlite"), 0o600)

    def test_what_an_earlier_version_left_open_is_closed(self):
        cfg = write_config(self.base, {"meetings_dir": self.base})
        self.assertEqual(self.run_module(cfg, "index").returncode, 0)
        index = os.path.join(self.base, "index.sqlite")
        settings = os.path.expanduser(config.CONFIG_DIR)
        os.makedirs(settings, exist_ok=True)
        os.chmod(index, 0o644)
        os.chmod(settings, 0o755)
        self.assertEqual(self.run_module(cfg, "index").returncode, 0)
        support.assert_mode(self, index, 0o600)
        support.assert_mode(self, settings, 0o700)

    def test_cli_subprocess_uses_configured_provider(self):
        port = self.serve({"choices": [{"message": {"content": RESPONSE}}]})
        cfg = write_config(
            self.base,
            {
                "meetings_dir": self.base,
                "me": "Sam Taylor",
                "llm": {
                    "provider": "openai-compatible",
                    "models": {"default": "m1"},
                    "openai_compatible": {"base_url": f"http://127.0.0.1:{port}/v1"},
                },
            },
        )
        meeting = os.path.join(self.base, "2026-12-02_1000_Review")
        os.makedirs(meeting)
        with open(os.path.join(meeting, "meta.json"), "w", encoding="utf-8") as f:
            json.dump(
                {
                    "version": 3,
                    "title": "Review",
                    "start": "2026-12-02T10:00:00+01:00",
                    "duration_s": 600,
                    "state": "transcribed",
                    "app": "Teams",
                    "participants": ["Sam Taylor", "Alice Martin"],
                },
                f,
            )
        turns = [
            {"start": 12.0, "end": 20.0, "speaker": "Sam Taylor", "text": "revisamos la web nueva y su diseño " * 4},
            {"start": 40.0, "end": 50.0, "speaker": "Bob Chen", "text": "me encargo de revisar la portada " * 4},
        ]
        with open(os.path.join(meeting, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump(turns, f)
        r = self.run_module(cfg, "after", meeting)
        self.assertEqual(self.srv.requests, 1, r.stderr)
        self.assertTrue(json.loads(r.stdout.splitlines()[-1])["ok"])

    def test_tests_never_use_the_real_config(self):
        self.assertFalse(config.config_path().startswith(os.path.expanduser("~/.config")))


if __name__ == "__main__":
    unittest.main()
