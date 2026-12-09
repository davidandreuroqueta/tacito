import json
import os
import shutil
import subprocess
import tempfile
from unittest import mock

import support

from tacito import audio, engines, storage, voices

DAN = [1.0, 0.2, 0.0, 0.1]
ANA = [0.0, 0.1, 1.0, 0.3]


class MeetingCase(support.IsolatedCase):
    def setUp(self):
        if not os.path.exists(audio.ffmpeg()):
            self.skipTest("no ffmpeg")
        self.tmp = tempfile.mkdtemp(prefix="tacito-test-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        support.use_config(
            self,
            {
                "meetings_dir": self.tmp,
                "me": "Sam",
                "others": "Otros",
                "room": "Sala",
                "language": "es",
                "engine": "fake",
                "summary": {"enabled": False},
                "corrections": {r"\bacme ?data\b": "Acme Data"},
                "heavy": {"locks": os.path.join(self.tmp, ".locks"), "max": 3, "min_free_memory_pct": 0},
                "voices": {
                    "library": os.path.join(self.tmp, "voices.json"),
                    "min_seconds_learn": 0,
                    "min_seconds_recognize": 0,
                },
            },
        )
        self.set_diarize(lambda wav16, tmp: {"turns": [], "embeddings": {}})
        self.d = os.path.join(self.tmp, "2026-11-24_1030_Comité-de-producto")
        os.makedirs(self.d)
        for name, freq in (("me", 440), ("others", 660)):
            subprocess.run(
                [
                    audio.ffmpeg(),
                    "-v",
                    "error",
                    "-f",
                    "lavfi",
                    "-i",
                    f"sine=frequency={freq}:duration=2",
                    "-ar",
                    "48000",
                    "-ac",
                    "1",
                    "-c:a",
                    "pcm_s16le",
                    os.path.join(self.d, f"{name}.wav"),
                ],
                check=True,
            )
        storage.save_meta(
            self.d,
            {
                "title": "Comité de producto",
                "title_source": "calendar",
                "start": "2026-11-24T10:30:00+01:00",
                "end": "2026-11-24T10:31:00+01:00",
                "duration_s": 60,
                "app": "Teams",
                "state": "recorded",
                "participants": ["Ana", "Luis"],
            },
        )

        def fake(wav16, tmp):
            if "room16" in wav16:
                return [{"start": 0.2, "end": 1.5, "text": "revisamos el proyecto en la sala"}], "fake"
            if "me16" in wav16:
                return [{"start": 0.1, "end": 1.0, "text": "propongo adelantar el lanzamiento"}], "fake"
            return [{"start": 1.1, "end": 1.9, "text": "de acuerdo con acme data"}], "fake"

        self.set_engine(fake)

    def set_engine(self, engine):
        patcher = mock.patch.dict(engines.ENGINES, {"fake": engine})
        patcher.start()
        self.addCleanup(patcher.stop)

    def set_diarize(self, diarize):
        patcher = mock.patch.object(voices, "diarize", diarize)
        patcher.start()
        self.addCleanup(patcher.stop)

    def two_voices(self):
        def engine(wav16, tmp):
            if "me16" in wav16:
                return [{"start": 0.0, "end": 0.3, "text": "empezamos"}], "fake"
            return [
                {"start": 0.4, "end": 0.9, "text": "yo veo bien el lanzamiento"},
                {"start": 1.0, "end": 1.5, "text": "pues yo no lo veo"},
            ], "fake"

        self.set_engine(engine)
        self.set_diarize(
            lambda wav16, tmp: {
                "turns": [[0.4, 0.95, "SPEAKER_00"], [0.95, 1.6, "SPEAKER_01"]],
                "embeddings": {"SPEAKER_00": DAN, "SPEAKER_01": ANA},
            }
        )

    def write_notes(self, d=None):
        d = d or self.d
        with open(os.path.join(d, "notas.md"), "w", encoding="utf-8") as f:
            f.write("# Fecha modificada\nMandar el Excel de tareas\n![](screenshots/001.png)\n")
        with open(os.path.join(d, "notas.json"), "w", encoding="utf-8") as f:
            json.dump(
                {
                    "version": 1,
                    "paragraphs": [
                        {"t": 1.0, "text": "# Fecha modificada"},
                        {"t": 4.0, "text": "Mandar el Excel de tareas"},
                    ],
                },
                f,
            )

    def read(self, name, d=None):
        with open(os.path.join(d or self.d, name), encoding="utf-8") as f:
            return f.read()

    def read_json(self, name, d=None):
        return json.loads(self.read(name, d))
