import http.server
import json
import os
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

import support

from tacito import config, llm, llm_transport, secrets

DRIP_BYTES = 100_000


class _Clock:
    def __init__(self, step):
        self.now, self.step = 0.0, step

    def monotonic(self):
        self.now += self.step
        return self.now


class _Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def drip(self, status):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(DRIP_BYTES))
        self.end_headers()
        for _ in range(DRIP_BYTES):
            if self.server.release.is_set():
                return
            self.wfile.write(b" ")
            self.wfile.flush()

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(n)
        srv = self.server
        srv.seen = {
            "method": "POST",
            "path": self.path,
            "headers": {k.lower(): v for k, v in self.headers.items()},
            "body": json.loads(body),
        }
        if srv.hang:
            srv.release.wait()
        srv.requests = getattr(srv, "requests", 0) + 1
        srv.bodies.append(json.loads(body))
        reply, status = srv.script.pop(0) if srv.script else (srv.reply, srv.status)
        payload = json.dumps(reply).encode()
        try:
            if srv.drip:
                self.drip(status)
                return
            self.send_response(status)
            if 300 <= status < 400:
                self.send_header("Location", "/elsewhere")
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
        except OSError:
            pass


class LLMBase(support.IsolatedCase):
    def setUp(self):
        self.addCleanup(config.reset)
        self._env = dict(os.environ)
        self._bin = llm.claude_bin
        self.srv = None
        self.tmp = tempfile.TemporaryDirectory()

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self._env)
        llm.claude_bin = self._bin
        if self.srv:
            self.srv.release.set()
            self.srv.shutdown()
            self.srv.server_close()
            self.thread.join()
        self.tmp.cleanup()

    def cfg(self, extra):
        support.use_config(self, extra)

    def serve(self, reply=None, *, status=200, hang=False, script=None, drip=False):
        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
        self.srv.daemon_threads = True
        self.srv.release = threading.Event()
        self.srv.reply, self.srv.status, self.srv.hang, self.srv.seen = reply, status, hang, None
        self.srv.script, self.srv.drip, self.srv.bodies = list(script or []), drip, []
        self.thread = threading.Thread(target=self.srv.serve_forever, daemon=True)
        self.thread.start()
        return self.srv.server_address[1]


class ClaudeCodeTests(LLMBase):
    def fake_bin(self, *, exit_code=0, out="ok", echo_stdin=False, err=""):
        args, stdin = os.path.join(self.tmp.name, "args"), os.path.join(self.tmp.name, "stdin")
        script = os.path.join(self.tmp.name, "fake-claude")
        with open(script, "w", encoding="utf-8") as f:
            f.write(
                f"#!{sys.executable}\nimport sys\nsent = sys.stdin.read()\n"
                f"open({args!r}, 'a').write(''.join(a + '\\n' for a in sys.argv[1:]))\n"
                f"open({args + '.system'!r}, 'w').write(open(sys.argv[-1], encoding='utf-8').read())\n"
                f"open({stdin!r}, 'w').write(sent)\n"
                f"sys.stdout.write({'sent + ' if echo_stdin else ''}{out!r})\n"
                f"sys.stderr.write({err!r})\nsys.exit({exit_code})\n"
            )
        os.chmod(script, os.stat(script).st_mode | stat.S_IXUSR)
        llm.claude_bin = lambda: script
        return args, stdin

    def test_claude_code_by_default_uses_legacy_models(self):
        self.cfg({"summary": {"model": "sonnet"}})
        args, stdin = self.fake_bin()
        self.assertEqual(llm.complete("summary", "S", "U", timeout=5), "ok")
        with open(args) as f:
            got = f.read().split("\n")[:-1]
        self.assertEqual(
            got[:-1],
            [
                "-p",
                "--model",
                "sonnet",
                "--tools",
                "",
                "--strict-mcp-config",
                "--setting-sources",
                "project",
                "--settings",
                '{"disableAllHooks": true}',
                "--output-format",
                "json",
                "--no-session-persistence",
                "--system-prompt-file",
            ],
        )
        with open(args + ".system") as f:
            self.assertEqual(f.read(), "S")
        self.assertFalse(os.path.exists(got[-1]))
        with open(stdin) as f:
            self.assertEqual(f.read(), "U")

    def test_claude_code_missing_binary(self):
        self.cfg({})
        llm.claude_bin = lambda: None
        with self.assertRaises(llm.LLMError):
            llm.complete("summary", "S", "U", timeout=5)

    def test_claude_code_failure_reports_stderr_tail_not_prompt(self):
        self.cfg({})
        self.fake_bin(exit_code=3, out="", echo_stdin=True, err="x" * 400 + "rate limited")
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "SECRETSYS", "SECRETUSER", timeout=5)
        msg = str(cm.exception)
        self.assertTrue(msg.startswith("claude-code: exit code 3: x"))
        self.assertTrue(msg.endswith("rate limited"))
        self.assertEqual(len(msg), len("claude-code: exit code 3: ") + 300)
        self.assertNotIn("SECRET", msg)

    def test_claude_code_failure_without_stderr(self):
        self.cfg({})
        self.fake_bin(exit_code=3, out="")
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertEqual(str(cm.exception), "claude-code: exit code 3")

    def test_claude_code_empty_output(self):
        self.cfg({})
        self.fake_bin(out="")
        with self.assertRaises(llm.LLMError):
            llm.complete("summary", "S", "U", timeout=5)

    def test_check_claude_code(self):
        self.cfg({})
        llm.claude_bin = lambda: None
        self.assertFalse(llm.check()[0])
        llm.claude_bin = lambda: "/bin/echo"
        self.assertTrue(llm.check()[0])


class HTTPProviderTests(LLMBase):
    def test_anthropic_request_shape(self):
        port = self.serve({"content": [{"type": "text", "text": " hola "}]})
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        self.assertEqual(llm.complete("summary", "S", "U", timeout=5), "hola")
        seen = self.srv.seen
        self.assertEqual((seen["method"], seen["path"]), ("POST", "/v1/messages"))
        self.assertEqual(seen["headers"]["x-api-key"], "k-test")
        self.assertEqual(seen["headers"]["anthropic-version"], "2023-06-01")
        self.assertEqual(
            seen["body"],
            {
                "model": "claude-haiku-5-5",
                "max_tokens": 8192,
                "system": "S",
                "messages": [{"role": "user", "content": "U"}],
            },
        )

    def test_openai_compatible_request_shape(self):
        port = self.serve({"choices": [{"message": {"content": "hola"}}]})
        self.cfg(
            {
                "llm": {
                    "provider": "openai-compatible",
                    "models": {"default": "m1"},
                    "openai_compatible": {"base_url": f"http://127.0.0.1:{port}/v1"},
                }
            }
        )
        self.assertEqual(llm.complete("live", "S", "U", timeout=5), "hola")
        seen = self.srv.seen
        self.assertEqual(seen["path"], "/v1/chat/completions")
        self.assertNotIn("authorization", seen["headers"])
        self.assertEqual(seen["body"]["model"], "m1")
        self.assertEqual(
            seen["body"]["messages"], [{"role": "system", "content": "S"}, {"role": "user", "content": "U"}]
        )

    def test_openai_compatible_sends_bearer_when_key_configured(self):
        port = self.serve({"choices": [{"message": {"content": "hola"}}]})
        self.cfg(
            {
                "llm": {
                    "provider": "openai-compatible",
                    "models": {"default": "m1"},
                    "openai_compatible": {
                        "base_url": f"http://127.0.0.1:{port}/v1",
                        "api_key_secret": "TACITO_TEST_KEY",
                    },
                }
            }
        )
        os.environ["TACITO_TEST_KEY"] = "sk-test"
        llm.complete("live", "S", "U", timeout=5)
        self.assertEqual(self.srv.seen["headers"]["authorization"], "Bearer sk-test")

    def test_http_error_has_status_not_body(self):
        port = self.serve({"error": "boom"}, status=500)
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertIn("500", str(cm.exception))
        self.assertNotIn("U", str(cm.exception))
        self.assertNotIn("S", str(cm.exception))
        self.assertNotIn("boom", str(cm.exception))

    def test_http_timeout(self):
        port = self.serve({"content": [{"type": "text", "text": "x"}]}, hang=True)
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        t0 = time.monotonic()
        with self.assertRaises(llm.LLMError):
            llm.complete("summary", "S", "U", timeout=0.5)
        self.assertLess(time.monotonic() - t0, 2)

    def _openai(self, port):
        self.cfg(
            {
                "llm": {
                    "provider": "openai-compatible",
                    "models": {"default": "m"},
                    "openai_compatible": {"base_url": f"http://127.0.0.1:{port}/v1"},
                }
            }
        )

    def test_openai_compatible_retries_with_max_completion_tokens(self):
        unsupported = {
            "error": {
                "message": "Unsupported parameter: 'max_tokens'. Use 'max_completion_tokens' instead.",
                "param": "max_tokens",
            }
        }
        ok = {"choices": [{"message": {"content": "ok"}, "finish_reason": "stop"}]}
        port = self.serve(script=[(unsupported, 400), (ok, 200)])
        self._openai(port)
        self.assertEqual(llm.complete("summary", "S", "U", timeout=5), "ok")
        self.assertEqual(len(self.srv.bodies), 2)
        self.assertEqual(self.srv.bodies[0]["max_tokens"], 8192)
        self.assertEqual(self.srv.bodies[1]["max_completion_tokens"], 8192)
        self.assertNotIn("max_tokens", self.srv.bodies[1])

    def test_openai_compatible_does_not_retry_other_400s(self):
        port = self.serve({"error": {"message": "model not found"}}, status=400)
        self._openai(port)
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertEqual(str(cm.exception), "openai-compatible: http 400")
        self.assertEqual(self.srv.requests, 1)

    def test_http_total_timeout_bounds_a_dripping_response(self):
        port = self.serve(drip=True)
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        with mock.patch.object(llm_transport, "time", _Clock(0.4)), self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=1)
        self.assertIn("timed out", str(cm.exception))

    def test_http_total_timeout_also_bounds_a_dripping_error_body(self):
        port = self.serve(status=400, drip=True)
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        with mock.patch.object(llm_transport, "time", _Clock(0.4)), self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=1)
        self.assertEqual(str(cm.exception), "anthropic: http 400")

    def test_redirect_is_not_followed(self):
        port = self.serve({"content": [{"type": "text", "text": "x"}]}, status=302)
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertEqual(str(cm.exception), "anthropic: http 302")
        self.assertEqual(self.srv.requests, 1)

    def test_anthropic_truncated_response(self):
        port = self.serve({"content": [{"type": "text", "text": "a medias"}], "stop_reason": "max_tokens"})
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertEqual(str(cm.exception), "anthropic: response truncated (max_tokens)")

    def test_openai_compatible_truncated_response(self):
        port = self.serve({"choices": [{"message": {"content": "a medias"}, "finish_reason": "length"}]})
        self.cfg(
            {
                "llm": {
                    "provider": "openai-compatible",
                    "models": {"default": "m"},
                    "openai_compatible": {"base_url": f"http://127.0.0.1:{port}/v1"},
                }
            }
        )
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertEqual(str(cm.exception), "openai-compatible: response truncated (max_tokens)")

    def test_anthropic_without_key_secret_name(self):
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"api_key_secret": None}}})
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertIn("anthropic: missing api key", str(cm.exception))

    def test_malformed_response_is_llm_error(self):
        port = self.serve({"unexpected": 1})
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        with self.assertRaises(llm.LLMError):
            llm.complete("summary", "S", "U", timeout=5)

    def test_empty_text_is_llm_error(self):
        port = self.serve({"choices": [{"message": {"content": "  "}}]})
        self.cfg(
            {
                "llm": {
                    "provider": "openai-compatible",
                    "models": {"default": "m"},
                    "openai_compatible": {"base_url": f"http://127.0.0.1:{port}/v1"},
                }
            }
        )
        with self.assertRaises(llm.LLMError):
            llm.complete("summary", "S", "U", timeout=5)

    def test_unknown_provider(self):
        self.cfg({"llm": {"provider": "nope"}})
        with self.assertRaises(llm.LLMError):
            llm.complete("summary", "S", "U", timeout=5)

    def test_check_http(self):
        self.cfg({"llm": {"provider": "openai-compatible"}})
        self.assertFalse(llm.check()[0])
        self.cfg({"llm": {"provider": "openai-compatible", "models": {"default": "m"}}})
        self.assertTrue(llm.check()[0])
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"api_key_secret": "TACITO_MISSING_KEY"}}})
        os.environ.pop("TACITO_MISSING_KEY", None)
        R_secreto = secrets.secret
        secrets.secret = lambda n: (_ for _ in ()).throw(RuntimeError("falta"))
        try:
            self.assertFalse(llm.check()[0])
        finally:
            secrets.secret = R_secreto

    def test_response_too_large(self):
        port = self.serve({"content": [{"type": "text", "text": "x" * 1_100_000}]})
        self.cfg({"llm": {"provider": "anthropic", "anthropic": {"base_url": f"http://127.0.0.1:{port}"}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        with self.assertRaises(llm.LLMError) as cm:
            llm.complete("summary", "S", "U", timeout=5)
        self.assertIn("response too large", str(cm.exception))


class ModuleIdentityTests(support.IsolatedCase):
    def test_llm_does_not_import_the_cli(self):
        code = "import sys, tacito.llm; sys.exit(int('tacito.cli' in sys.modules))"
        result = subprocess.run([sys.executable, "-I", "-c", code], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)


class AskTests(support.IsolatedCase):
    def test_ask_returns_the_completion(self):
        with mock.patch.object(llm, "complete", return_value="hola") as complete:
            self.assertEqual(llm.ask("summary", "S", "U", timeout=5), "hola")
        complete.assert_called_once_with("summary", "S", "U", timeout=5)

    def test_ask_relabels_provider_errors(self):
        with (
            mock.patch.object(llm, "complete", side_effect=llm.LLMError("500")),
            self.assertRaises(llm.LLMError) as cm,
        ):
            llm.ask("summary", "S", "U", timeout=5)
        self.assertEqual(str(cm.exception), "The model failed: 500")


class ModelForTests(LLMBase):
    def test_unknown_role(self):
        with self.assertRaises(llm.LLMError) as cm:
            llm.model_for("nope")
        self.assertEqual(str(cm.exception), "unknown role: nope")
        with self.assertRaises(llm.LLMError):
            llm.complete("nope", "S", "U", timeout=5)

    def test_role_override(self):
        self.cfg({"llm": {"models": {"live": "x"}}})
        self.assertEqual(llm.model_for("live"), "x")
        self.assertEqual(llm.model_for("summary"), "haiku")

    def test_default_then_legacy(self):
        self.cfg({"live": {"model": "opus"}, "llm": {"models": {"default": "d"}}})
        self.assertEqual(llm.model_for("brief"), "d")
        self.cfg({"summary": {"model": "sonnet"}, "live": {"model": "opus"}, "email": {"model": "haiku"}})
        self.assertEqual(llm.model_for("after"), "sonnet")
        self.assertEqual(llm.model_for("live"), "opus")
        self.assertEqual(llm.model_for("email"), "haiku")

    def test_openai_without_model_fails(self):
        self.cfg({"llm": {"provider": "openai-compatible"}})
        with self.assertRaises(llm.LLMError) as cm:
            llm.model_for("summary")
        self.assertIn("openai-compatible: choose a model in Settings", str(cm.exception))


if __name__ == "__main__":
    unittest.main()
