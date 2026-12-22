import io
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock

import support
from meeting_case import MeetingCase

from tacito import audio, elevenlabs, engines, storage, transcribe, transcript_cleanup, transcript_md


class CleanupTests(support.IsolatedCase):
    def test_echo_is_removed_and_own_speech_is_not(self):
        me = [
            {"start": 10.0, "end": 13.0, "text": "the launch date of the new website is in four weeks"},
            {"start": 20.0, "end": 22.0, "text": "ok, I will check it myself tomorrow"},
        ]
        others = [{"start": 9.8, "end": 13.2, "text": "The launch date of the new website is in 4 weeks."}]
        kept, removed = transcript_cleanup.remove_echo(me, others, me16=None, others16=None)
        self.assertEqual(removed, 1)
        self.assertEqual([s["text"] for s in kept], ["ok, I will check it myself tomorrow"])

    def test_loops_keep_one_repetition(self):
        segs = [{"start": i, "end": i + 1, "text": "Thanks for watching the video."} for i in range(6)]
        out, warnings = transcript_cleanup.remove_loops(segs)
        self.assertEqual(len(out), 1)
        self.assertEqual(out[0]["end"], 6)
        self.assertTrue(warnings)

    def said(self, *segments):
        return [
            {"start": i, "end": i + 1, "track": track, "text": "Good morning everyone.", **voice}
            for i, (track, voice) in enumerate(segments)
        ]

    def test_a_sentence_repeated_by_another_person_is_not_a_loop(self):
        ana, dan = {"voice": "Speaker 1"}, {"voice": "Speaker 2"}
        segs = self.said(("me", {}), ("others", ana), ("others", dan))
        out, _ = transcript_cleanup.remove_loops(segs)
        self.assertEqual(
            [(s["track"], s.get("voice")) for s in out],
            [("me", None), ("others", "Speaker 1"), ("others", "Speaker 2")],
        )

    def test_loops_of_two_tracks_at_once_keep_one_repetition_of_each(self):
        out, warnings = transcript_cleanup.remove_loops(self.said(*[("me", {}), ("others", {})] * 4))
        self.assertEqual([(s["track"], s["end"]) for s in out], [("me", 7), ("others", 8)])
        self.assertEqual(len(warnings), 1)

    def test_turns_merge_same_speaker_and_corrections_apply(self):
        segs = [
            {"start": 0, "end": 2, "speaker": "Sam", "text": "hello"},
            {"start": 2.5, "end": 4, "speaker": "Sam", "text": "how are you"},
            {"start": 5, "end": 6, "speaker": "Otros", "text": "fine"},
        ]
        merged = transcript_cleanup.turns(segs)
        self.assertEqual([x["text"] for x in merged], ["hello how are you", "fine"])
        support.use_config(self, {"corrections": {r"\bacme ?data\b": "Acme Data"}})
        self.assertEqual(
            transcript_cleanup.correct("we saw it at acme data and chat gpt"), "we saw it at Acme Data and ChatGPT"
        )

    def test_turns_do_not_merge_different_voices_of_the_same_track(self):
        segs = [
            {"start": 0, "end": 1, "speaker": "Otros", "voice": "Persona 1", "text": "a"},
            {"start": 1, "end": 2, "speaker": "Otros", "voice": "Persona 2", "text": "b"},
        ]
        self.assertEqual(len(transcript_cleanup.turns(segs)), 2)

    def test_first_existing_skips_small_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            small, big = os.path.join(tmp, "small.bin"), os.path.join(tmp, "big.bin")
            with open(small, "wb") as f:
                f.write(b"<html>error</html>")
            with open(big, "wb") as f:
                f.write(bytes(100_001))
            self.assertEqual(engines.first_existing([os.path.join(tmp, "none"), small, big]), big)
            self.assertIsNone(engines.first_existing([small]))

    def test_glossary_prompt_lists_terms_without_repeats(self):
        support.use_config(
            self, {"language": "es", "glossary": ["Acme", "Globex"], "extra_glossary": ["Acme", "Initech"]}
        )
        prompt = engines.glossary_prompt()
        self.assertTrue(prompt.endswith("Términos: Acme, Globex, Initech."))


class TranscribeTests(MeetingCase):
    def test_unknown_engine_is_an_error(self):
        support.use_config(self, {"engine": "nope"})
        with self.assertRaisesRegex(RuntimeError, "unknown engine: nope"):
            transcribe.transcribe(self.d, storage.read_meta(self.d))

    def test_transcript_files_and_header(self):
        m = transcribe.transcribe(self.d, storage.read_meta(self.d))
        self.assertEqual(m["state"], "transcribed")
        self.assertEqual((m["turns"], m["words"]), (2, 9))
        md = self.read("transcript.md")
        self.assertIn("**[00:00:00] Sam:** propongo adelantar el lanzamiento", md)
        self.assertIn("Otros:** de acuerdo con Acme Data", md)
        self.assertIn("**Participantes:** Ana, Luis", md)
        self.assertEqual([t["speaker"] for t in self.read_json("transcript.json")], ["Sam", "Otros"])

    def test_rewrite_keeps_the_summary_and_the_notes(self):
        m = transcribe.transcribe(self.d, storage.read_meta(self.d))
        with open(os.path.join(self.d, "resumen.md"), "w", encoding="utf-8") as f:
            f.write("- A decision.\n")
        self.write_notes()
        transcript_md.rewrite_transcript(self.d, m)
        md = self.read("transcript.md")
        self.assertIn("## Resumen\n\n- A decision.", md)
        self.assertLess(md.index("## Tus notas"), md.index("## Transcripción"))
        self.assertIn("### Fecha modificada", md)

    def test_silent_track_is_reported_and_skipped(self):
        subprocess.run(
            [
                audio.ffmpeg(),
                "-y",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "anullsrc=r=48000:cl=mono",
                "-t",
                "2",
                "-c:a",
                "pcm_s16le",
                os.path.join(self.d, "others.wav"),
            ],
            check=True,
        )
        m = transcribe.transcribe(self.d, storage.read_meta(self.d))
        self.assertTrue(any("pista «others» en silencio" in a for a in m["warnings"]), m["warnings"])
        self.assertEqual([t["speaker"] for t in self.read_json("transcript.json")], ["Sam"])


class WhisperInvocationTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-whisper-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.model = self.big_file("model.bin")
        self.vad = self.big_file("vad.bin")
        self.commands = []

    def big_file(self, name):
        path = os.path.join(self.tmp, name)
        with open(path, "wb") as f:
            f.write(b"0" * 200_000)
        return path

    def run_engine(self, glossary=("Acme Data", "duración modificada"), **whisper_cpp):
        support.use_config(
            self,
            {
                "whisper_cpp": {"models": [self.model], "vad": [self.vad], **whisper_cpp},
                "glossary": list(glossary),
                "extra_glossary": [],
            },
        )

        def fake_run(args, **kwargs):
            self.commands.append(args)
            with open(args[args.index("-of") + 1] + ".json", "w", encoding="utf-8") as f:
                json.dump({"transcription": [{"offsets": {"from": 0, "to": 1500}, "text": " hola"}]}, f)
            return mock.Mock(returncode=0, stderr="")

        with mock.patch.object(engines.subprocess, "run", side_effect=fake_run):
            segments, label = engines.engine_whisper_cpp("/x/me16.wav", self.tmp)
        self.assertEqual(len(self.commands), 1)
        return self.commands[0], segments, label

    def test_default_command_carries_the_glossary_without_context(self):
        args, segments, label = self.run_engine()
        self.assertEqual(args[args.index("-mc") + 1], "0")
        self.assertIn("--carry-initial-prompt", args)
        prompt = args[args.index("--prompt") + 1]
        self.assertEqual(prompt, engines.glossary_prompt())
        self.assertIn("Acme Data, duración modificada", prompt)
        self.assertEqual(segments, [{"start": 0.0, "end": 1.5, "text": "hola"}])
        self.assertTrue(label.endswith("VAD"))

    def test_no_prompt_without_glossary(self):
        args, _, _ = self.run_engine(glossary=())
        self.assertNotIn("--prompt", args)
        self.assertNotIn("--carry-initial-prompt", args)

    def test_configured_max_context_is_passed(self):
        args, _, _ = self.run_engine(max_context=64)
        self.assertEqual(args[args.index("-mc") + 1], "64")

    def test_vad_flags_when_a_vad_model_exists(self):
        args, _, _ = self.run_engine()
        self.assertEqual(args[args.index("--vad") :], ["--vad", "-vm", self.vad])

    def test_no_vad_flags_without_a_vad_model(self):
        args, _, label = self.run_engine(vad=[os.path.join(self.tmp, "missing.bin")])
        self.assertNotIn("--vad", args)
        self.assertNotIn("-vm", args)
        self.assertFalse(label.endswith("VAD"))


class ElevenLabsRequestTests(support.IsolatedCase):
    def body_for(self, language):
        support.use_config(self, {"language": language, "elevenlabs": {"secret": "X"}})
        sent = []

        def fake_urlopen(req, timeout=None):
            sent.append(req.data)
            return mock.MagicMock(__enter__=lambda s: io.BytesIO(b'{"words": []}'), __exit__=lambda *a: False)

        tmp = tempfile.mkdtemp(prefix="tacito-eleven-")
        self.addCleanup(shutil.rmtree, tmp, ignore_errors=True)
        with (
            mock.patch.object(
                elevenlabs.subprocess, "run", side_effect=lambda args, **kw: open(args[-1], "wb").close()
            ),
            mock.patch.object(elevenlabs.secrets, "secret", return_value="key"),
            mock.patch.object(elevenlabs.urllib.request, "urlopen", side_effect=fake_urlopen),
        ):
            elevenlabs.transcribe("/x/me16.wav", tmp)
        return sent[0].decode("utf-8", errors="replace")

    def test_language_code_follows_the_configured_language(self):
        self.assertIn('name="language_code"\r\n\r\nspa\r\n', self.body_for("es"))
        self.assertIn('name="language_code"\r\n\r\neng\r\n', self.body_for("en"))
        self.assertIn('name="language_code"\r\n\r\ndeu\r\n', self.body_for("de"))

    def test_unknown_language_is_left_to_auto_detection(self):
        self.assertNotIn("language_code", self.body_for("xx"))


class ElevenLabsWordsTests(support.IsolatedCase):
    def word(self, start, end, text):
        return {"type": "word", "start": start, "end": end, "text": text}

    def test_words_group_into_segments_split_by_pauses(self):
        words = [
            self.word(0.0, 0.4, "Hello"),
            {"type": "spacing", "text": " "},
            self.word(0.5, 0.9, "there."),
            {"type": "audio_event", "text": "(laughs)"},
            self.word(2.0, 2.3, "Next"),
        ]
        self.assertEqual(
            elevenlabs.segments_from_words(words),
            [{"start": 0.0, "end": 0.9, "text": "Hello there."}, {"start": 2.0, "end": 2.3, "text": "Next"}],
        )

    def test_a_long_run_without_pauses_is_cut(self):
        words = [self.word(i * 0.1, i * 0.1 + 0.05, "x" * 50) for i in range(10)]
        self.assertGreater(len(elevenlabs.segments_from_words(words)), 1)

    def test_language_codes(self):
        self.assertEqual(
            [elevenlabs.language_code(x) for x in ("es", "pt_BR", "spa", "xx")], ["spa", "por", "spa", None]
        )


if __name__ == "__main__":
    unittest.main()
