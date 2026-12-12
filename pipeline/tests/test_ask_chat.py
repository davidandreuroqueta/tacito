import contextlib
import io
import json
import os
import stat
import subprocess
import time
import unittest
from unittest import mock

import support
from test_brief import TemporaryIndex

from tacito import ask, ask_chat, ask_session, llm, llm_claude, llm_http, llm_usage

QA = "2026-11-25_1000_QA"
OTHER = "2026-11-26_1000_Otra"


def run_ask(*args):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = ask.main(list(args))
    return code, json.loads(out.getvalue())


def claude_result(text, cost, session="s"):
    usage = {"input_tokens": 3, "cache_creation_input_tokens": 100, "cache_read_input_tokens": 50, "output_tokens": 7}
    doc = {"type": "result", "is_error": False, "result": text, "session_id": session, "total_cost_usd": cost}
    return json.dumps({**doc, "usage": usage})


class FakeClaude:
    def __init__(self):
        self.calls = []
        self.replies = []

    def __call__(self, argv, *, input, cwd, **kwargs):
        self.calls.append({"argv": argv, "input": input, "cwd": cwd})
        code, out = self.replies.pop(0) if self.replies else (0, claude_result("- Respuesta", 0.001 * len(self.calls)))
        return subprocess.CompletedProcess(argv, code, out, "No conversation found" if code else "")

    def flag(self, call, name):
        argv = self.calls[call]["argv"]
        return argv[argv.index(name) + 1] if name in argv else None


class ChatCase(TemporaryIndex):
    def setUp(self):
        super().setUp()
        self.fake = FakeClaude()
        mock.patch.object(llm, "claude_bin", return_value="/bin/claude").start()
        mock.patch.object(llm_claude.subprocess, "run", side_effect=self.fake).start()
        self.addCleanup(mock.patch.stopall)

    def usage_lines(self):
        with open(llm_usage.log_path(), encoding="utf-8") as f:
            return [json.loads(line) for line in f]

    def tearDown(self):
        for name in ("chat-0001", "chat-0002"):
            ask_session.end(name)
        with contextlib.suppress(FileNotFoundError):
            os.remove(llm_usage.log_path())
        super().tearDown()


class SessionFiles(ChatCase):
    def test_saving_a_chat_removes_the_ones_idle_for_a_day(self):
        for name in ("chat-0001", "chat-0002"):
            ask_session.save(ask_session.State(name, "anthropic", "m"))
        past = time.time() - ask_session.MAX_IDLE_S - 60
        os.utime(ask_session.path("chat-0001"), (past, past))
        ask_session.save(ask_session.State("chat-0002", "anthropic", "m"))
        self.assertIsNone(ask_session.load("chat-0001"))
        self.assertIsNotNone(ask_session.load("chat-0002"))

    def test_the_model_never_gets_the_folder_path(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        self.assertNotIn(os.path.expanduser("~"), self.fake.calls[0]["input"])
        self.assertNotIn(QA, self.fake.calls[0]["input"])


class ClaudeSessions(ChatCase):
    def test_first_turn_creates_the_session_and_follow_ups_resume_it(self):
        code, first = run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        self.assertEqual(code, 0, first)
        session = first["session"]
        self.assertEqual(
            (session["id"], session["turns"], session["new_meetings"], session["reset"]), ("chat-0001", 1, 1, False)
        )
        uuid = self.fake.flag(0, "--session-id")
        self.assertIsNotNone(uuid)
        self.assertIsNone(self.fake.flag(0, "--resume"))
        self.assertNotIn("--no-session-persistence", self.fake.calls[0]["argv"])
        self.assertEqual(self.fake.calls[0]["cwd"], llm_claude.workdir())
        self.assertIn("### Seguimiento QA", self.fake.calls[0]["input"])
        self.assertIn("OPEN TASKS:", self.fake.calls[0]["input"])
        mode = stat.S_IMODE(os.stat(ask_session.path("chat-0001")).st_mode)
        self.assertEqual(mode, 0o600)

        code, second = run_ask("¿Y quién las tiene?", "--folder", QA, "--session", "chat-0001")
        self.assertEqual(code, 0, second)
        self.assertEqual(self.fake.flag(1, "--resume"), uuid)
        self.assertIsNone(self.fake.flag(1, "--session-id"))
        sent = self.fake.calls[1]["input"]
        self.assertNotIn("### Seguimiento QA", sent)
        self.assertTrue(sent.startswith(ask_chat.KNOWN_MEETINGS))
        self.assertLess(len(sent), len(self.fake.calls[0]["input"]) // 2)
        self.assertEqual((second["session"]["turns"], second["session"]["new_meetings"]), (2, 0))
        self.assertGreater(second["session"]["context_chars"], session["context_chars"])
        costs = [line["cost_usd"] for line in self.usage_lines()]
        self.assertEqual(len(costs), 2)
        self.assertAlmostEqual(costs[0], 0.001)
        self.assertAlmostEqual(costs[1], 0.001)

    def test_a_follow_up_only_adds_the_meetings_not_sent_yet(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        code, result = run_ask("¿Y en el comité?", "--folder", OTHER, "--session", "chat-0001")
        self.assertEqual(code, 0, result)
        sent = self.fake.calls[1]["input"]
        self.assertIn("MORE MEETINGS:", sent)
        self.assertIn("### Comité de diseño", sent)
        self.assertNotIn("### Seguimiento QA", sent)
        self.assertNotIn("OPEN TASKS:", sent)
        self.assertEqual(result["session"]["new_meetings"], 1)
        state = ask_session.load("chat-0001")
        self.assertEqual([os.path.basename(f) for f in state.folders], [QA, OTHER])

    def test_a_follow_up_that_finds_nothing_reuses_the_meetings_already_sent(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        code, result = run_ask("¿Y?", "--session", "chat-0001")
        self.assertEqual(code, 0, result)
        self.assertEqual([s["title"] for s in result["sources"]], ["Seguimiento QA"])
        self.assertEqual(result["session"]["new_meetings"], 0)
        self.assertTrue(self.fake.calls[1]["input"].startswith(ask_chat.KNOWN_MEETINGS))
        _, fresh = run_ask("¿Y?")
        self.assertGreater(len(fresh["sources"]), 1)

    def test_passing_the_context_cap_starts_a_fresh_session(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        state = ask_session.load("chat-0001")
        state.context_chars = ask_session.MAX_CONTEXT_CHARS - 10
        ask_session.save(state)
        code, result = run_ask("¿Y ahora?", "--folder", QA, "--session", "chat-0001")
        self.assertEqual(code, 0, result)
        self.assertTrue(result["session"]["reset"])
        self.assertEqual(result["session"]["turns"], 1)
        self.assertNotEqual(self.fake.flag(1, "--session-id"), self.fake.flag(0, "--session-id"))
        self.assertIn("### Seguimiento QA", self.fake.calls[1]["input"])

    def test_too_many_turns_starts_a_fresh_session(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        state = ask_session.load("chat-0001")
        state.turns = ask_session.MAX_TURNS
        ask_session.save(state)
        _, result = run_ask("¿Y ahora?", "--folder", QA, "--session", "chat-0001")
        self.assertTrue(result["session"]["reset"])

    def test_a_new_model_starts_a_fresh_session(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        support.use_config(self, {"meetings_dir": self.root, "language": "es", "llm": {"models": {"live": "sonnet"}}})
        _, result = run_ask("¿Y ahora?", "--folder", QA, "--session", "chat-0001")
        self.assertTrue(result["session"]["reset"])
        self.assertEqual(self.fake.flag(1, "--model"), "sonnet")

    def test_a_lost_claude_session_is_started_again(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        self.fake.replies = [(1, "")]
        code, result = run_ask("¿Y ahora?", "--folder", QA, "--session", "chat-0001")
        self.assertEqual(code, 0, result)
        self.assertTrue(result["session"]["reset"])
        self.assertIsNotNone(self.fake.flag(1, "--resume"))
        self.assertIsNotNone(self.fake.flag(2, "--session-id"))
        self.assertFalse(self.usage_lines()[1]["ok"])

    def test_a_failing_first_turn_is_an_error_line(self):
        self.fake.replies = [(1, "")]
        code, result = run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        self.assertEqual((code, result["ok"]), (1, False))
        self.assertTrue(result["error"].startswith("The model failed: claude-code: exit code 1"))
        self.assertIsNone(ask_session.load("chat-0001"))

    def test_a_broken_session_file_starts_over(self):
        os.makedirs(os.path.dirname(ask_session.path("chat-0001")), exist_ok=True)
        with open(ask_session.path("chat-0001"), "w") as f:
            f.write("{nope")
        _, result = run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        self.assertEqual((result["session"]["turns"], result["session"]["reset"]), (1, False))
        with open(ask_session.path("chat-0001"), "w") as f:
            f.write("[]")
        self.assertIsNone(ask_session.load("chat-0001"))

    def test_without_a_session_nothing_is_stored(self):
        code, result = run_ask("¿Qué tareas quedan?", "--folder", QA)
        self.assertEqual(code, 0, result)
        self.assertNotIn("session", result)
        self.assertIn("--no-session-persistence", self.fake.calls[0]["argv"])
        self.assertFalse(
            os.path.exists(os.path.dirname(ask_session.path("chat-0001")))
            and os.listdir(os.path.dirname(ask_session.path("chat-0001")))
        )


class EndSession(ChatCase):
    def test_end_session_deletes_the_file(self):
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0001")
        self.assertEqual(
            run_ask("--end-session", "chat-0001"), (0, {"ok": True, "session": "chat-0001", "ended": True})
        )
        self.assertEqual(run_ask("--end-session", "chat-0001")[1]["ended"], False)

    def test_bad_session_ids_are_refused(self):
        for argv in (["q", "--session", "short"], ["--end-session", "../../etc"], ["q", "--session", "a" * 65]):
            with self.subTest(argv=argv):
                code, result = run_ask(*argv)
                self.assertEqual((code, result["ok"]), (2, False))


class HTTPSessions(ChatCase):
    def setUp(self):
        super().setUp()
        self.bodies = []
        self.reply = {"content": [{"type": "text", "text": "Hola"}], "usage": {"input_tokens": 5, "output_tokens": 2}}
        mock.patch.object(llm_http, "request_json", side_effect=self.post).start()
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        self.addCleanup(os.environ.pop, "ANTHROPIC_API_KEY", None)

    def post(self, name, url, *, headers, body, timeout):
        self.bodies.append(json.loads(json.dumps(body)))
        return self.reply

    def use(self, provider):
        llm_cfg = {"provider": provider, "models": {"default": "m1"}}
        support.use_config(self, {"meetings_dir": self.root, "language": "es", "llm": llm_cfg})

    def test_anthropic_resends_the_messages_with_cache_breakpoints(self):
        self.use("anthropic")
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0002")
        code, result = run_ask("¿Y quién?", "--folder", QA, "--session", "chat-0002")
        self.assertEqual(code, 0, result)
        messages = self.bodies[1]["messages"]
        self.assertEqual([m["role"] for m in messages], ["user", "assistant", "user"])
        self.assertEqual(messages[0]["content"][0]["cache_control"], {"type": "ephemeral"})
        self.assertIn("### Seguimiento QA", messages[0]["content"][0]["text"])
        self.assertEqual(messages[1]["content"], "Hola")
        self.assertEqual(messages[2]["content"][0]["cache_control"], {"type": "ephemeral"})
        self.assertNotIn("### Seguimiento QA", messages[2]["content"][0]["text"])
        self.assertEqual(self.fake.calls, [])

    def test_openai_compatible_keeps_the_conversation(self):
        self.use("openai-compatible")
        self.reply = {"choices": [{"message": {"content": "Hola"}, "finish_reason": "stop"}]}
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0002")
        run_ask("¿Y quién?", "--folder", QA, "--session", "chat-0002")
        roles = [m["role"] for m in self.bodies[1]["messages"]]
        self.assertEqual(roles, ["system", "user", "assistant", "user"])
        self.assertIsInstance(self.bodies[1]["messages"][1]["content"], str)

    def test_http_failures_are_not_retried(self):
        self.use("anthropic")
        run_ask("¿Qué tareas quedan?", "--folder", QA, "--session", "chat-0002")
        self.reply = {"content": "nope"}
        code, result = run_ask("¿Y quién?", "--folder", QA, "--session", "chat-0002")
        self.assertEqual((code, len(self.bodies)), (1, 2))
        self.assertIn("unexpected response shape", result["error"])


if __name__ == "__main__":
    unittest.main()
