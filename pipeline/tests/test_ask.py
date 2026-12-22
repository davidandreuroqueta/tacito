import contextlib
import io
import json
import os
import sys
import unittest
from datetime import datetime
from unittest import mock

import support
from test_brief import Past, TemporaryIndex

from tacito import ask, ask_context, cli, index, llm


def run_ask(*args):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = ask.main(list(args))
    return code, json.loads(out.getvalue())


class Words(support.IsolatedCase):
    def test_spanish_question_keeps_only_content_words(self):
        self.assertEqual(
            ask.search_words("¿Qué acordamos con Ana sobre los roles en la última reunión?"), ["ana", "roles"]
        )

    def test_english_question_keeps_only_content_words(self):
        self.assertEqual(
            ask.search_words("What did we agree with Luis about the report last week?"), ["luis", "report"]
        )

    def test_numbers_and_repeats_are_dropped(self):
        self.assertEqual(ask.search_words("Globex globex 2026 roles"), ["globex", "roles"])

    def test_recent_questions_are_detected_in_both_languages(self):
        self.assertTrue(ask.about_recent("¿Qué acordamos en la última reunión?"))
        self.assertTrue(ask.about_recent("¿Qué pasó ayer?"))
        self.assertTrue(ask.about_recent("What happened this week?"))
        self.assertTrue(ask.about_recent("the latest 1:1"))
        self.assertFalse(ask.about_recent("¿Qué roles tiene Ana?"))


class Budgets(support.IsolatedCase):
    def test_budget_is_shared_evenly(self):
        self.assertEqual(ask_context.budgets(0), [])
        self.assertEqual(ask_context.budgets(1), [ask_context.MAX_CONTEXT])
        self.assertEqual(ask_context.budgets(3, 90), [30, 30, 30])


class AskCase(TemporaryIndex):
    def setUp(self):
        super().setUp()
        self.complete = mock.patch.object(llm, "complete", return_value="- Ana confirma los roles — lunes").start()
        self.addCleanup(mock.patch.stopall)

    def folder(self, name):
        return os.path.join(self.root, name)

    def sent(self):
        (role, system, body), kwargs = self.complete.call_args
        return role, system, body, kwargs


class FindMeetings(AskCase):
    def test_search_finds_the_meeting_by_its_words(self):
        found = ask.find_meetings("¿Qué decidió el comité de diseño?")
        self.assertEqual(found[0].folder, self.folder("2026-11-26_1000_Otra"))

    def test_recent_questions_always_bring_the_three_latest(self):
        found = [s.folder for s in ask.find_meetings("¿Qué se dijo ayer del comité?")]
        latest = [self.folder(n) for n in ("2026-12-05_1000_Futura", "2026-11-26_1000_Otra", "2026-11-25_1000_QA")]
        self.assertEqual(found[:3], latest)
        self.assertEqual(len(found), len(set(found)))
        self.assertLessEqual(len(found), ask.MAX_MEETINGS)

    def test_recent_question_without_content_words_brings_more_latest_meetings(self):
        self.add_meeting(Past("2026-12-06_1000_A", "A", ["Sam"], "- a\n"))
        self.add_meeting(Past("2026-12-07_1000_B", "B", ["Sam"], "- b\n"))
        found = [s.title for s in ask.find_meetings("¿Qué tareas quedaron pendientes esta semana?")]
        self.assertEqual(
            found, ["B", "A", "Validación QA Globex", "Comité de diseño", "Seguimiento QA", "Validación QA Globex"]
        )

    def test_no_match_falls_back_to_the_latest_meetings(self):
        found = [s.folder for s in ask.find_meetings("¿Algo sobre xilófonos?")]
        self.assertEqual(found[0], self.folder("2026-12-05_1000_Futura"))
        self.assertEqual(len(found), 4)

    def test_only_stop_words_falls_back_to_the_latest_meetings(self):
        self.assertEqual(len(ask.find_meetings("¿Qué hay?")), 4)

    def test_no_meetings_at_all(self):
        support.use_config(self, {"meetings_dir": os.path.join(self.tmp.name, "empty"), "language": "es"})
        self.assertEqual(ask.find_meetings("¿Qué roles hay?"), [])


class Answer(AskCase):
    def test_answer_contract_and_what_the_model_receives(self):
        code, result = run_ask("¿Qué", "pasó", "con", "Globex?")
        self.assertEqual(code, 0)
        self.assertEqual(set(result), {"ok", "answer", "sources"})
        self.assertEqual(result["answer"], "- Ana confirma los roles, lunes")
        self.assertEqual(set(result["sources"][0]), {"folder", "title", "date"})
        self.assertIn("Validación QA Globex", [s["title"] for s in result["sources"]])
        role, system, body, kwargs = self.sent()
        self.assertEqual((role, kwargs), ("ask", {"timeout": ask.TIMEOUT_S}))
        self.assertIn("Spanish", system)
        self.assertIn("Today is", system)
        self.assertIn("### Validación QA Globex · 2026-11-20 10:00 · Ana Pérez", body)
        self.assertIn("Otros: hablamos de roles y de Entra ID", body)
        self.assertIn('- Revisar logs · Alice Martin · from "Seguimiento QA" (2026-11-25)', body)
        self.assertTrue(body.endswith("QUESTION:\n¿Qué pasó con Globex?"))

    def test_history_keeps_the_last_four_turns(self):
        turns = [{"question": f"q{i}", "answer": f"a{i}"} for i in range(6)]
        code, _ = run_ask("¿Y los roles?", "--history", json.dumps(turns))
        self.assertEqual(code, 0)
        body = self.sent()[2]
        self.assertNotIn("q1\n", body)
        self.assertIn("EARLIER QUESTION:\nq2\nEARLIER ANSWER:\na2", body)
        self.assertLess(body.index("a5"), body.index("QUESTION:\n¿Y los roles?"))

    def test_scoped_meeting_is_the_only_context(self):
        folder = self.folder("2026-11-25_1000_QA")
        code, result = run_ask("¿Qué tareas quedan?", "--folder", "2026-11-25_1000_QA")
        self.assertEqual(code, 0)
        self.assertEqual(result["sources"], [{"folder": folder, "title": "Seguimiento QA", "date": "2026-11-25 10:00"}])
        body = self.sent()[2]
        self.assertNotIn("Comité de diseño", body)
        self.assertIn("- [ ] Revisar logs · Alice Martin", body)
        self.assertIn("- [x] Cerrar · no owner", body)

    def test_scoped_meeting_by_absolute_path(self):
        code, result = run_ask("¿Qué tareas quedan?", "--folder", self.folder("2026-11-26_1000_Otra"))
        self.assertEqual((code, result["sources"][0]["title"]), (0, "Comité de diseño"))

    def test_folders_outside_the_meetings_dir_are_refused(self):
        for folder in ("../meetings", "/etc", "missing", os.path.join(self.tmp.name)):
            with self.subTest(folder=folder):
                code, result = run_ask("¿Qué?", "--folder", folder)
                self.assertEqual(code, 1)
                self.assertFalse(result["ok"])
                self.assertIn("unknown folder", result["error"])
        self.complete.assert_not_called()

    def test_model_failure_is_an_error_line(self):
        self.complete.side_effect = llm.LLMError("claude-code: timed out")
        code, result = run_ask("¿Qué pasó con Globex?")
        self.assertEqual((code, result), (1, {"ok": False, "error": "The model failed: claude-code: timed out"}))

    def test_today_reaches_the_prompt(self):
        ask.answer(ask.Request("¿Qué pasó ayer?", None, []), today=datetime(2026, 12, 11))
        self.assertIn("Today is Friday 2026-12-11", self.sent()[1])

    def test_through_the_command_line(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = cli.main(["ask", "¿Qué pasó con Globex?"])
        self.assertEqual((code, json.loads(out.getvalue())["ok"]), (0, True))

    def test_the_question_can_come_by_standard_input(self):
        out = io.StringIO()
        question = mock.patch.object(sys, "stdin", io.StringIO("--help me,\n¿qué pasó con Globex?\n"))
        with question, contextlib.redirect_stdout(out):
            code = cli.main(["ask", "-"])
        self.assertEqual((code, json.loads(out.getvalue())["ok"]), (0, True))
        self.assertTrue(self.sent()[2].endswith("QUESTION:\n--help me,\n¿qué pasó con Globex?"))


class Usage(support.IsolatedCase):
    def test_bad_usage_exits_two_with_a_json_error(self):
        cases = [
            (),
            ("   ",),
            ("x" * (ask.MAX_QUESTION + 1),),
            ("q", "--history", "not json"),
            ("q", "--history", '{"question": "a"}'),
            ("q", "--history", '[{"question": "a"}]'),
            ("q", "--unknown"),
        ]
        for args in cases:
            with self.subTest(args=args[:1]), mock.patch.object(llm, "complete") as complete:
                code, result = run_ask(*args)
                self.assertEqual(code, 2)
                self.assertFalse(result["ok"])
                self.assertTrue(result["error"])
                complete.assert_not_called()

    def test_an_empty_or_too_long_standard_input_is_bad_usage(self):
        for text in ("", " \n", "x" * (ask.MAX_QUESTION + 1)):
            with self.subTest(length=len(text)), mock.patch.object(sys, "stdin", io.StringIO(text)):
                self.assertEqual(run_ask("-")[0], 2)


class Context(TemporaryIndex):
    def test_summary_json_sections_win_over_summary_md(self):
        folder = self.add_meeting(Past("2026-12-01_0900_Sync", "Sync", ["Sam"], "- old markdown\n", tasks=[]))
        with open(os.path.join(folder, "summary.json"), "w", encoding="utf-8") as f:
            json.dump({"sections": [{"title": "Decisions", "points": [{"text": "Ship it"}, "bad"]}, "bad"]}, f)
        self.assertEqual(ask_context.summary_text(folder), "Decisions:\n- Ship it")

    def test_summary_md_and_transcript_md_are_the_fallbacks(self):
        folder = self.add_meeting(Past("2026-12-01_0900_Sync", "Sync", ["Sam"], "- from markdown\n"))
        os.remove(os.path.join(folder, "transcript.json"))
        self.assertEqual(ask_context.summary_text(folder), "- from markdown")
        self.assertIn("hablamos de roles", ask_context.transcript_text(folder))

    def test_notes_and_truncation(self):
        folder = self.add_meeting(Past("2026-12-01_0900_Sync", "Sync", ["Sam"], "- s\n"))
        with open(os.path.join(folder, "notes.md"), "w", encoding="utf-8") as f:
            f.write("call the bank ![shot](screenshots/1.png)")
        with open(os.path.join(folder, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump(
                [{"start": 0, "end": 1, "speaker": "Sam", "text": "opening " + "word " * 2000 + "final agreement"}], f
            )
        index.index_one(folder)
        block = ask_context.meeting_block(ask_context.source_from_meta(folder), 1000)
        self.assertIn("USER NOTES:\ncall the bank", block)
        self.assertIn("[... truncated ...]", block)
        self.assertIn("Sam: opening", block)
        self.assertIn("final agreement", block)
        self.assertLess(len(block), 1100)

    def test_a_question_after_the_separator_may_start_with_a_dash(self):
        request = ask.parse(["--folder", "x", "--", "--help"])
        self.assertEqual(request.question, "--help")
        self.assertEqual(request.folder, "x")

    def test_empty_meeting_and_no_meetings(self):
        folder = self.add_meeting(Past("2026-12-01_0900_Sync", "", [], ""))
        for name in ("transcript.json", "transcript.md", "summary.md"):
            os.remove(os.path.join(folder, name))
        block = ask_context.meeting_block(ask_context.source_from_meta(folder), 0)
        self.assertIn("no participants", block)
        self.assertIn("SUMMARY:\n(none)", block)
        self.assertIn("TRANSCRIPT:\n(none)", block)
        self.assertEqual(ask_context.context_text([], []), "MEETINGS:\n\n(no meetings found)\n\nOPEN TASKS:\n(none)")


if __name__ == "__main__":
    unittest.main()
