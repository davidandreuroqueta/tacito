import contextlib
import io
import json
import os
import subprocess
import unittest
from datetime import UTC, datetime, timedelta
from unittest import mock

import support

from tacito import cli, exclusive_lock, llm, llm_claude, llm_http, llm_usage, llm_usage_report
from tacito.llm_types import LLMError, Usage

RESULT = {
    "type": "result",
    "is_error": False,
    "result": " Hola ",
    "total_cost_usd": 0.004,
    "usage": {
        "input_tokens": 2,
        "cache_creation_input_tokens": 600,
        "cache_read_input_tokens": 400,
        "output_tokens": 9,
    },
}


class ClaudeOutput(support.IsolatedCase):
    def test_result_object_after_noise(self):
        reply = llm_claude.parse("Synced: profile\n" + json.dumps(RESULT))
        self.assertEqual(reply.text, "Hola")
        self.assertEqual(reply.usage, Usage(1002, 9, 400, 0.004))
        self.assertEqual(reply.session_cost_usd, 0.004)

    def test_cost_of_a_resumed_turn_is_the_difference(self):
        self.assertAlmostEqual(llm_claude.parse(json.dumps(RESULT), 0.001).usage.cost_usd, 0.003)
        self.assertEqual(llm_claude.parse(json.dumps(RESULT), 0.01).usage.cost_usd, 0.0)

    def test_errors_and_missing_text(self):
        for doc in ({**RESULT, "is_error": True, "subtype": "error_max_turns"}, {"type": "result", "is_error": False}):
            with self.subTest(doc=doc), self.assertRaises(LLMError):
                llm_claude.parse(json.dumps(doc))
        with self.assertRaises(LLMError) as cm:
            llm_claude.parse(json.dumps({**RESULT, "is_error": True}))
        self.assertEqual(str(cm.exception), "claude-code: error")

    def test_malformed_or_plain_output_is_the_text_without_usage(self):
        for out in ('{"type": "result", "result": ', "just text", '{"answer": 1}'):
            with self.subTest(out=out):
                reply = llm_claude.parse(out)
                self.assertEqual((reply.text, reply.usage), (out, Usage()))

    def test_odd_usage_values_are_unknown(self):
        doc = {**RESULT, "usage": "x", "total_cost_usd": True}
        self.assertEqual(llm_claude.parse(json.dumps(doc)).usage, Usage())
        doc = {**RESULT, "usage": {"input_tokens": 1.5, "output_tokens": False}}
        self.assertEqual(llm_claude.parse(json.dumps(doc)).usage.input_tokens, None)


class HTTPUsage(support.IsolatedCase):
    def test_anthropic(self):
        data = {"usage": {"input_tokens": 10, "cache_read_input_tokens": 90, "output_tokens": 4}}
        self.assertEqual(llm_http.anthropic_usage(data), Usage(100, 4, 90, None))
        self.assertEqual(llm_http.anthropic_usage({}), Usage())

    def test_openai_compatible(self):
        data = {"usage": {"prompt_tokens": 50, "completion_tokens": 5, "prompt_tokens_details": {"cached_tokens": 20}}}
        self.assertEqual(llm_http.openai_usage(data), Usage(50, 5, 20, None))
        data = {"usage": {"prompt_tokens": 50, "completion_tokens": 5, "cost": 0.01}}
        self.assertEqual(llm_http.openai_usage(data), Usage(50, 5, None, 0.01))
        self.assertEqual(llm_http.openai_usage({"usage": None}), Usage())


class UsageLog(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        support.use_config(self, {})
        self.addCleanup(self.remove)
        self.remove()

    def remove(self):
        for path in (llm_usage.log_path(), llm_usage.log_path() + ".lock"):
            with contextlib.suppress(FileNotFoundError):
                os.remove(path)

    def lines(self):
        with open(llm_usage.log_path(), encoding="utf-8") as f:
            return [json.loads(line) for line in f]

    def fake_run(self, code, out):
        done = subprocess.CompletedProcess([], code, out, "")
        mock.patch.object(llm, "claude_bin", return_value="/bin/claude").start()
        mock.patch.object(llm_claude.subprocess, "run", return_value=done).start()
        self.addCleanup(mock.patch.stopall)

    def test_every_call_appends_a_line_without_text(self):
        self.fake_run(0, json.dumps(RESULT))
        self.assertEqual(llm.complete("summary", "SECRET-SYSTEM", "SECRET-USER", timeout=5), "Hola")
        (line,) = self.lines()
        self.assertEqual(
            set(line),
            {
                "at",
                "role",
                "provider",
                "model",
                "seconds",
                "input_chars",
                "output_chars",
                "input_tokens",
                "output_tokens",
                "cache_read_tokens",
                "cost_usd",
                "ok",
            },
        )
        self.assertEqual(
            (line["role"], line["provider"], line["model"], line["ok"]), ("summary", "claude-code", "haiku", True)
        )
        self.assertEqual((line["input_chars"], line["output_chars"], line["input_tokens"]), (24, 4, 1002))
        with open(llm_usage.log_path(), encoding="utf-8") as f:
            self.assertNotIn("SECRET", f.read())

    def test_failed_calls_are_logged_too(self):
        self.fake_run(2, "")
        with self.assertRaises(LLMError):
            llm.complete("email", "S", "U", timeout=5)
        line = self.lines()[0]
        self.assertEqual((line["ok"], line["output_chars"], line["cost_usd"]), (False, 0, None))

    def test_the_log_keeps_the_last_lines(self):
        call = llm_usage.Call("live", "claude-code", "haiku", 1.0, 1, 1, True, Usage())
        with mock.patch.object(llm_usage, "TRIM_ABOVE_BYTES", 500), mock.patch.object(llm_usage, "KEEP_LINES", 3):
            for _ in range(10):
                llm_usage.record(call)
        self.assertLessEqual(len(self.lines()), 4)

    def test_a_busy_lock_skips_the_line(self):
        call = llm_usage.Call("live", "claude-code", "haiku", 1.0, 1, 1, True, Usage())
        with (
            mock.patch.object(llm_usage, "LOCK_TIMEOUT_S", 0.0),
            mock.patch.object(exclusive_lock, "acquire", return_value=False),
        ):
            llm_usage.record(call)
        self.assertFalse(os.path.exists(llm_usage.log_path()))

    def test_report_sums_by_role_and_provider_since_n_days(self):
        now = datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
        rows = [
            ("ask", "claude-code", now - timedelta(days=1), 100, 0.01),
            ("ask", "claude-code", now - timedelta(hours=1), 50, 0.02),
            ("summary", "anthropic", now - timedelta(days=2), None, None),
            ("summary", "anthropic", now - timedelta(days=40), 9999, 9.0),
        ]
        for role, provider, at, tokens, cost in rows:
            llm_usage.record(llm_usage.Call(role, provider, "m", 2.0, 1, 1, True, Usage(tokens, 1, None, cost)), at)
        with open(llm_usage.log_path(), "a", encoding="utf-8") as f:
            f.write("not json\n[1]\n" + json.dumps({"at": "yesterday"}) + "\n")
        report = llm_usage_report.report(30, now)
        self.assertEqual(report["calls"], 3)
        self.assertEqual(
            report["by_role"]["ask"],
            {"calls": 2, "input_tokens": 150, "output_tokens": 2, "cost_usd": 0.03, "seconds": 4.0},
        )
        self.assertEqual(report["by_provider"]["anthropic"]["input_tokens"], None)
        self.assertEqual(report["by_provider"]["anthropic"]["cost_usd"], None)
        self.assertEqual(report["total"]["calls"], 3)
        self.assertEqual(report["since"], "2026-11-11T12:00:00+00:00")

    def test_usage_command(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = cli.main(["usage", "--days", "7"])
        doc = json.loads(out.getvalue())
        self.assertEqual((code, doc["ok"], doc["calls"], doc["total"]["cost_usd"]), (0, True, 0, None))
        for argv in (["usage", "--days", "0"], ["usage", "--days", "x"]):
            out = io.StringIO()
            with self.subTest(argv=argv), contextlib.redirect_stdout(out):
                self.assertEqual(cli.main(argv), 2)
                self.assertFalse(json.loads(out.getvalue())["ok"])


if __name__ == "__main__":
    unittest.main()
