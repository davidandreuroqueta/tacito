import json
import os
import signal
import subprocess
import sys
import unittest

import support
from meeting_case import MeetingCase

from tacito import engines, storage

HANGING_WHISPER = f"""#!{sys.executable}
import os, sys, time
with open(os.path.join(os.path.dirname(sys.argv[0]), "pid"), "w") as f:
    f.write(str(os.getpid()))
time.sleep(120)
"""


@unittest.skipIf(support.WINDOWS, "Windows ends a process without a signal")
class TerminationTests(MeetingCase):
    def start_a_transcription(self):
        cli, model = os.path.join(self.tmp, "whisper-cli"), os.path.join(self.tmp, "model.bin")
        with open(cli, "w", encoding="utf-8") as f:
            f.write(HANGING_WHISPER)
        os.chmod(cli, 0o755)
        with open(model, "wb") as f:
            f.write(bytes(engines.MIN_MODEL_BYTES + 1))
        settings = os.path.join(self.tmp, "config.json")
        locks = os.path.join(self.tmp, ".locks")
        with open(settings, "w", encoding="utf-8") as f:
            json.dump(
                {
                    "meetings_dir": self.tmp,
                    "engine": "whisper_cpp",
                    "whisper_cpp": {"bin": cli, "models": [model], "vad": []},
                    "heavy": {"locks": locks, "max": 1, "min_free_memory_pct": 0},
                },
                f,
            )
        return subprocess.Popen(
            [sys.executable, "-I", "-m", "tacito", "process", self.d],
            env={**os.environ, "TACITO_CONFIG": settings},
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    def test_closing_the_app_ends_the_model_and_leaves_the_meeting_to_be_transcribed_later(self):
        with self.start_a_transcription() as transcription:
            self.addCleanup(transcription.kill)
            model = support.pid_written_to(os.path.join(self.tmp, "pid"))
            transcription.send_signal(signal.SIGTERM)
            self.assertEqual(transcription.wait(10), 143)
        self.assertTrue(support.exits_within(model, 5))
        self.assertEqual(storage.read_meta(self.d)["state"], "recorded")
        self.assertEqual([x for x in os.listdir(os.path.join(self.tmp, ".locks")) if x.startswith("slot-")], [])


if __name__ == "__main__":
    unittest.main()
