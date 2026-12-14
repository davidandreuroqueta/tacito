import contextlib
import http.server
import io
import json
import os
import socket
import threading
import unittest

import support

from tacito import cli, llm_models


class _Models(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.server.seen.append((self.path, {k.lower(): v for k, v in self.headers.items()}))
        payload = json.dumps(self.server.reply).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class ModelsCase(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _Models)
        self.srv.seen, self.srv.reply = [], {"data": [{"id": "b-model"}, {"id": "claude-haiku-5-5"}, {"id": 3}]}
        thread = threading.Thread(target=self.srv.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(self.srv.server_close)
        self.addCleanup(self.srv.shutdown)
        self.base = f"http://127.0.0.1:{self.srv.server_address[1]}"
        self.addCleanup(os.environ.pop, "ANTHROPIC_API_KEY", None)

    def run_cli(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = cli.main(["models", *args])
        return code, json.loads(out.getvalue())

    def test_claude_code_lists_the_aliases_without_network(self):
        support.use_config(self, {})
        code, doc = self.run_cli()
        self.assertEqual(code, 0)
        expected = {
            "ok": True,
            "provider": "claude-code",
            "models": ["haiku", "sonnet", "opus"],
            "suggested": "haiku",
            "error": None,
        }
        self.assertEqual(doc, expected)
        support.use_config(self, {"llm": {"models": {"default": "opus"}}})
        self.assertEqual(self.run_cli()[1]["suggested"], "opus")
        self.assertEqual(self.srv.seen, [])

    def test_anthropic_reads_the_models_endpoint_with_the_key(self):
        support.use_config(self, {"llm": {"anthropic": {"base_url": self.base}}})
        os.environ["ANTHROPIC_API_KEY"] = "k-test"
        code, doc = self.run_cli("--provider", "anthropic")
        self.assertEqual(
            (code, doc["models"], doc["suggested"], doc["error"]),
            (0, ["b-model", "claude-haiku-5-5"], "claude-haiku-5-5", None),
        )
        path, headers = self.srv.seen[0]
        self.assertTrue(path.startswith("/v1/models"))
        self.assertEqual(headers["x-api-key"], "k-test")

    def test_anthropic_without_key_reports_the_error(self):
        support.use_config(self, {"llm": {"anthropic": {"base_url": self.base, "api_key_secret": None}}})
        doc = self.run_cli("--provider", "anthropic")[1]
        self.assertEqual((doc["ok"], doc["models"], doc["suggested"]), (True, [], None))
        self.assertIn("missing api key", doc["error"])

    def test_openai_compatible_preview_with_another_base_url(self):
        support.use_config(self, {"llm": {"provider": "openai-compatible", "models": {"default": "b-model"}}})
        code, doc = self.run_cli("--base-url", self.base + "/v1/")
        self.assertEqual((code, doc["provider"], doc["suggested"]), (0, "openai-compatible", "b-model"))
        path, headers = self.srv.seen[0]
        self.assertEqual(path, "/v1/models")
        self.assertNotIn("authorization", headers)

    def test_a_preview_of_another_server_never_gets_the_saved_key(self):
        compatible = {"base_url": "https://api.openai.com/v1", "api_key_secret": "OPENAI_API_KEY"}
        support.use_config(self, {"llm": {"provider": "openai-compatible", "openai_compatible": compatible}})
        os.environ["OPENAI_API_KEY"] = "k-test"
        self.addCleanup(os.environ.pop, "OPENAI_API_KEY", None)
        self.assertEqual(self.run_cli("--base-url", self.base + "/v1")[0], 0)
        self.assertNotIn("authorization", self.srv.seen[0][1])

    def test_unreachable_server_and_odd_shapes_are_errors_not_failures(self):
        support.use_config(self, {})
        doc = llm_models.listing("openai-compatible", f"http://127.0.0.1:{free_port()}/v1")
        self.assertEqual((doc["ok"], doc["models"], doc["error"]), (True, [], "openai-compatible: connection failed"))
        self.srv.reply = {"models": []}
        doc = llm_models.listing("openai-compatible", self.base)
        self.assertEqual(doc["error"], "openai-compatible: unexpected response shape")
        support.use_config(self, {"llm": {"openai_compatible": {"base_url": None}}})
        self.assertEqual(llm_models.listing("openai-compatible")["error"], "openai-compatible: missing base_url")

    def test_bad_arguments(self):
        support.use_config(self, {})
        for argv in (["--provider", "nope"], ["--base-url", "file:///etc"], ["--what"]):
            with self.subTest(argv=argv):
                code, doc = self.run_cli(*argv)
                self.assertEqual((code, doc["ok"]), (2, False))
        with self.assertRaises(ValueError):
            llm_models.listing("nope")


if __name__ == "__main__":
    unittest.main()
