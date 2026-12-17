import contextlib
import io
import json
import os
import shutil
import sys
import tempfile
import unittest
from unittest import mock

import support

from tacito import audio, config, doctor, engines


class DoctorTests(support.IsolatedCase):
    def run_doctor(self):
        out = io.StringIO()
        with (
            contextlib.redirect_stdout(out),
            mock.patch.object(doctor, "plugins_check", return_value=(True, "plugins: ok")),
            mock.patch.object(audio, "ffmpeg", lambda: sys.executable),
        ):
            rc = doctor.doctor()
        return rc, out.getvalue()

    def test_known_engine_passes(self):
        support.use_config(self, {"engine": "fake", "summary": {"enabled": False}, "voices": {"enabled": False}})
        self.addCleanup(engines.ENGINES.pop, "fake", None)
        engines.ENGINES["fake"] = lambda wav16, tmp: ([], "fake")
        rc, out = self.run_doctor()
        self.assertEqual(rc, 0, out)
        self.assertIn("✓ engine: fake", out)
        self.assertIn("plugins: ok", out)

    def test_counts_the_known_people_of_the_voice_library(self):
        tmp = tempfile.mkdtemp(prefix="tacito-doctor-")
        self.addCleanup(shutil.rmtree, tmp, ignore_errors=True)
        library = os.path.join(tmp, "voices.json")
        with open(library, "w", encoding="utf-8") as f:
            json.dump({"version": 1, "people": {"Ana": [{"embedding": [0.1]}], "Dan": [{"embedding": [0.2]}]}}, f)
        support.use_config(
            self, {"engine": "fake", "summary": {"enabled": False}, "voices": {"enabled": True, "library": library}}
        )
        self.addCleanup(engines.ENGINES.pop, "fake", None)
        engines.ENGINES["fake"] = lambda wav16, tmp: ([], "fake")
        rc, out = self.run_doctor()
        self.assertEqual(rc, 0, out)
        self.assertIn("2 known people", out)

    def test_unknown_engine_fails(self):
        support.use_config(self, {"engine": "nonexistent", "summary": {"enabled": False}, "voices": {"enabled": False}})
        rc, out = self.run_doctor()
        self.assertEqual(rc, 1, out)
        self.assertIn("✗ engine: nonexistent", out)

    def test_missing_ffmpeg_fails(self):
        support.use_config(self, {"engine": "fake", "summary": {"enabled": False}, "voices": {"enabled": False}})
        out = io.StringIO()
        with (
            contextlib.redirect_stdout(out),
            mock.patch.object(doctor, "plugins_check", return_value=(True, "plugins: ok")),
            mock.patch.object(audio, "ffmpeg", lambda: "/no/such/ffmpeg"),
        ):
            rc = doctor.doctor()
        self.assertEqual(rc, 1)
        self.assertIn("✗ ffmpeg", out.getvalue())
        self.assertIn(config.config_path(), out.getvalue())


class EngineDoctorTests(support.IsolatedCase):
    run_doctor = DoctorTests.run_doctor

    def quiet(self, engine):
        support.use_config(self, {"engine": engine, "summary": {"enabled": False}, "voices": {"enabled": False}})

    def test_whisper_cpp_without_a_model_fails_and_names_where_it_looked(self):
        support.use_config(
            self,
            {
                "summary": {"enabled": False},
                "voices": {"enabled": False},
                "whisper_cpp": {"bin": sys.executable, "models": ["/no/model.bin"], "vad": []},
            },
        )
        rc, out = self.run_doctor()
        self.assertEqual(rc, 1)
        self.assertIn("✗ model: none of ['/no/model.bin']", out)
        self.assertIn("· VAD silero: no", out)

    def test_mlx_engines_need_uv(self):
        self.quiet("parakeet")
        with mock.patch.object(doctor.platforms, "find_tool", return_value=None):
            rc, out = self.run_doctor()
        self.assertEqual(rc, 1)
        self.assertIn("✗ uv not found", out)

    def test_elevenlabs_reports_a_missing_key_without_failing_the_rest(self):
        self.quiet("elevenlabs")
        with mock.patch.object(doctor.secrets, "secret", side_effect=RuntimeError("missing secret ELEVENLABS_API_KEY")):
            rc, out = self.run_doctor()
        self.assertEqual(rc, 1)
        self.assertIn("✗ missing secret ELEVENLABS_API_KEY", out)


class InvalidConfigDoctorTests(support.IsolatedCase):
    def test_an_invalid_config_is_reported_and_fails(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "config.json")
            with open(path, "w", encoding="utf-8") as f:
                f.write('{"llm": "x"}')
            out = io.StringIO()
            with mock.patch.dict(os.environ, {"TACITO_CONFIG": path}), contextlib.redirect_stdout(out):
                config.reset()
                self.addCleanup(config.reset)
                code = doctor.doctor()
        self.assertEqual(code, 1)
        self.assertIn(f"Config: {path} (invalid)", out.getvalue())
        self.assertIn("✗ llm must be an object, not text", out.getvalue())


if __name__ == "__main__":
    unittest.main()
