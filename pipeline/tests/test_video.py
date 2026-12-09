import json
import os
import subprocess

import support
from meeting_case import MeetingCase

from tacito import audio, process, storage, video


class ChooseInstantsTests(support.IsolatedCase):
    def test_notes_first_then_spaced_scenes_and_a_cap(self):
        r = video.choose_instants(
            [100, 101, 500], [5, 110, 130, 400, 900], duration=1000, policy=video.FramePolicy(spacing=20, maximum=40)
        )
        self.assertEqual(
            r, [(5, "scene"), (100, "note"), (130, "scene"), (400, "scene"), (500, "note"), (900, "scene")]
        )
        self.assertEqual(
            len(
                video.choose_instants([], list(range(0, 5000, 30)), duration=5000, policy=video.FramePolicy(maximum=10))
            ),
            10,
        )
        self.assertEqual(video.choose_instants([], [], duration=700), [(150, "periodic"), (450, "periodic")])
        self.assertEqual(video.choose_instants([-3, 2000], [], duration=100), [(50, "periodic")])


class ExtractFramesTests(MeetingCase):
    def record_screen(self, name: str) -> str:
        path = os.path.join(self.d, name)
        r = subprocess.run(
            [
                audio.ffmpeg(),
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "color=c=red:s=320x240:d=30:r=5",
                "-f",
                "lavfi",
                "-i",
                "color=c=blue:s=320x240:d=10:r=5",
                "-filter_complex",
                "[0:v][1:v]concat=n=2:v=1[v]",
                "-map",
                "[v]",
                "-pix_fmt",
                "yuv420p",
                path,
            ]
        )
        if r.returncode != 0:
            self.skipTest("ffmpeg without a video encoder")
        return path

    def test_frames_at_notes_and_scene_changes(self):
        path = self.record_screen("screen.mp4")
        self.write_notes()
        m = storage.read_meta(self.d)
        m["screen"] = {"file": "screen.mp4", "offset_s": 2.0}
        storage.save_meta(self.d, m)
        m = process.process(self.d)
        taken = [(c["t"], c["reason"]) for c in m["auto_screenshots"]]
        self.assertIn((4.0, "note"), taken)
        self.assertTrue(any(c["reason"] == "scene" and 31 <= c["t"] <= 33 for c in m["auto_screenshots"]), taken)
        for c in m["auto_screenshots"]:
            self.assertTrue(c["file"].startswith("screenshots/auto/"), c["file"])
            self.assertTrue(os.path.exists(os.path.join(self.d, c["file"])))
        self.assertTrue(os.path.exists(path))
        self.assertIn("## Capturas de pantalla", self.read("transcript.md"))

    def test_legacy_meeting_keeps_its_video_and_its_screenshots_folder(self):
        path = self.record_screen("pantalla.mp4")
        os.makedirs(os.path.join(self.d, "capturas"))
        with open(os.path.join(self.d, "meta.json"), "w", encoding="utf-8") as f:
            json.dump(
                {
                    "version": 2,
                    "titulo": "Comité",
                    "estado": "grabada",
                    "duracion_s": 60,
                    "pantalla": {"fichero": "pantalla.mp4", "desfase_s": 2.0},
                },
                f,
            )
        m = process.process(self.d)
        self.assertTrue(m["auto_screenshots"])
        for c in m["auto_screenshots"]:
            self.assertTrue(c["file"].startswith("capturas/auto/"), c["file"])
            self.assertTrue(os.path.exists(os.path.join(self.d, c["file"])))
        self.assertTrue(os.path.exists(path))
        self.assertFalse(os.path.exists(os.path.join(self.d, "screenshots")))
        self.assertFalse(os.path.exists(os.path.join(self.d, "screen.mp4")))

    def test_unreadable_video_is_an_error(self):
        with open(os.path.join(self.d, "screen.mp4"), "wb") as f:
            f.write(b"not a video")
        with self.assertRaisesRegex(ValueError, "cannot read the video duration"):
            video.extract_frames(self.d, storage.read_meta(self.d))

    def test_a_broken_video_does_not_fail_processing(self):
        with open(os.path.join(self.d, "screen.mp4"), "wb") as f:
            f.write(b"not a video")
        m = process.process(self.d)
        self.assertEqual(m["state"], "transcribed")
        self.assertNotIn("auto_screenshots", m)
