import os
import shutil
import subprocess
import tempfile
import unittest

import support

from tacito import audio


@unittest.skipUnless(os.path.exists(audio.ffmpeg()), "ffmpeg is not installed")
class AudioTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-audio-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        support.use_config(self, {})

    def tone(self, name: str, seconds: int = 2) -> str:
        path = os.path.join(self.tmp, name)
        subprocess.run(
            [
                audio.ffmpeg(),
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                f"sine=frequency=440:duration={seconds}",
                "-ar",
                "48000",
                "-ac",
                "1",
                "-c:a",
                "pcm_s16le",
                path,
            ],
            check=True,
        )
        return path

    def test_track_source_prefers_the_recovered_version(self):
        original = self.tone("others.wav")
        self.assertEqual(audio.track_source(self.tmp, "others"), original)
        self.assertIsNone(audio.track_source(self.tmp, "me"))
        recovered = os.path.join(self.tmp, "others.recovered.wav")
        shutil.copy(original, recovered)
        self.assertEqual(audio.track_source(self.tmp, "others"), recovered)

    def test_track_source_finds_legacy_names(self):
        def touch(name: str) -> str:
            path = os.path.join(self.tmp, name)
            with open(path, "wb"):
                pass
            return path

        self.assertEqual(audio.track_source(self.tmp, "me"), None)
        mine = touch("yo.m4a")
        self.assertEqual(audio.track_source(self.tmp, "me"), mine)
        touch("otros.m4a")
        recovered = touch("otros.recuperado.wav")
        self.assertEqual(audio.track_source(self.tmp, "others"), recovered)
        touch("sala.wav")
        new = touch("room.wav")
        self.assertEqual(audio.track_source(self.tmp, "room"), new)

    def test_tracks_are_named_in_english(self):
        self.assertEqual(audio.TRACKS, ("me", "others", "room"))

    def test_to_16k_and_duration(self):
        out = os.path.join(self.tmp, "out16.wav")
        audio.to_16k(self.tone("me.wav"), out)
        self.assertAlmostEqual(audio.wav_duration(out), 2.0, delta=0.05)
        self.assertEqual(audio.wav_duration(os.path.join(self.tmp, "missing.wav")), 0.0)

    def test_volume_and_rms_tell_sound_from_silence(self):
        out = os.path.join(self.tmp, "out16.wav")
        audio.to_16k(self.tone("me.wav"), out)
        self.assertGreater(audio.mean_volume(out), -40.0)
        self.assertGreater(audio.rms(out, 0.0, 1.0), 1000.0)
        self.assertEqual(audio.rms(out, 5.0, 6.0), 0.0)

    def test_compress_replaces_the_wav_unless_asked_to_keep_it(self):
        self.tone("me.wav")
        made = audio.compress(self.tmp)
        self.assertEqual([os.path.basename(x) for x in made], ["me.m4a"])
        self.assertFalse(os.path.exists(os.path.join(self.tmp, "me.wav")))

    def test_compress_also_compresses_a_legacy_track_and_keeps_its_name(self):
        self.tone("otros.wav")
        made = audio.compress(self.tmp)
        self.assertEqual([os.path.basename(x) for x in made], ["otros.m4a"])
        self.assertEqual(os.listdir(self.tmp), ["otros.m4a"])

    def test_compress_keeps_the_wav_when_it_fails(self):
        bad = os.path.join(self.tmp, "me.wav")
        with open(bad, "wb") as f:
            f.write(b"not audio")
        self.assertEqual(audio.compress(self.tmp), [])
        self.assertTrue(os.path.exists(bad))


if __name__ == "__main__":
    unittest.main()
