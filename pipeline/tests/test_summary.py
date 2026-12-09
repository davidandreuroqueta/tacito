import io
import json
import os
import unittest
from contextlib import redirect_stderr
from unittest import mock

from after_case import AfterCase

from tacito import llm, process, storage, summary, voices


class SummaryTests(AfterCase):
    def test_process_writes_summary_md_and_after_json(self):
        m = process.process(self.d)
        self.assertEqual(m["state"], "summarized")
        with open(os.path.join(self.d, "summary.md"), encoding="utf-8") as f:
            self.assertEqual(f.read(), "- Se revisó la web nueva\n")
        self.assertEqual(self._summary()["template"], "client")

    def test_process_finishes_when_the_model_fails(self):
        self._fake_claude(1)
        m = process.process(self.d)
        self.assertEqual(m["state"], "transcribed")
        self.assertFalse(os.path.exists(os.path.join(self.d, "summary.json")))
        self.assertTrue(os.path.exists(os.path.join(self.tmp, "INDEX.md")))
        rc, r = self._run("after", self.d)
        self.assertEqual((rc, r["ok"]), (1, False))

    def test_summary_degrades_when_the_provider_fails(self):
        def fails(role, system, text, *, timeout):
            raise llm.LLMError("500")

        original, llm.complete = llm.complete, fails
        self.addCleanup(setattr, llm, "complete", original)
        out = io.StringIO()
        with redirect_stderr(out):
            m = process.process(self.d)
        self.assertEqual(m["state"], "transcribed")
        self.assertFalse(os.path.exists(os.path.join(self.d, "summary.md")))
        self.assertTrue(os.path.exists(os.path.join(self.tmp, "INDEX.md")))
        self.assertIn("The model failed: 500", out.getvalue())
        self.assertNotIn("web nueva", out.getvalue())


class SummaryConcurrencyTests(AfterCase):
    def setUp(self):
        super().setUp()
        turns = [
            {"start": 12.0, "end": 20.0, "speaker": "Sam", "text": "we review the roadmap and the budget " * 3},
            {"start": 40.0, "end": 50.0, "speaker": "Speaker 2", "voice": "Speaker 2", "text": "I take it " * 20},
        ]
        with open(os.path.join(self.d, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump(turns, f)
        voice = {"id": "Speaker 2", "track": "others", "name": None, "seconds": 10.0, "embedding": None}
        with open(os.path.join(self.d, "voices.json"), "w", encoding="utf-8") as f:
            json.dump({"version": 1, "voices": [voice]}, f)
        storage.save_meta(self.d, dict(self.meta, voices=["Speaker 2"]))

    def test_naming_voices_while_the_model_writes_the_summary_is_not_lost(self):
        def model_answers_after_a_concurrent_naming(*args, **kwargs):
            voices.name_voices(self.d, {"Speaker 2": "Dan"})
            return "Title: Roadmap review\n- Speaker 2 takes the budget"

        with (
            mock.patch.object(llm, "ask", model_answers_after_a_concurrent_naming),
            redirect_stderr(io.StringIO()),
        ):
            summary.summarize(self.d, storage.read_meta(self.d))
        meta = storage.read_meta(self.d)
        self.assertEqual((meta["voices"], meta["state"]), (["Dan"], "summarized"))
        self.assertEqual(storage.read_json(os.path.join(self.d, "transcript.json"), [])[1]["speaker"], "Dan")
        with open(os.path.join(self.d, "transcript.md"), encoding="utf-8") as f:
            transcript = f.read()
        self.assertIn("Dan:**", transcript)
        self.assertNotIn("Speaker 2", transcript)
        with open(os.path.join(self.d, "summary.md"), encoding="utf-8") as f:
            self.assertEqual(f.read(), "- Dan takes the budget\n")


if __name__ == "__main__":
    unittest.main()
