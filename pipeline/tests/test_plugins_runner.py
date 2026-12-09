import contextlib
import dataclasses
import importlib.util
import os
import select
import sys
import tempfile
import textwrap
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest import mock

import support
from test_plugins_host import start_http_fake

from tacito.plugins import command_hook, launch, manifest, runner, tool_result

HERE = os.path.dirname(os.path.abspath(__file__))
EXAMPLES = os.path.join(os.path.dirname(os.path.dirname(HERE)), "plugins", "examples")
FAKE_SERVER = os.path.join(HERE, "fake_mcp_server.py")
BLOCK_FOREVER = "import os; os.read(os.pipe()[0], 1)"


def temp_dir(case):
    tmp = tempfile.TemporaryDirectory()
    case.addCleanup(tmp.cleanup)
    return os.path.realpath(tmp.name)


def make_plugin(root, servers=None):
    return manifest.Plugin("demo", "0.1.0", "demo", root, (), (), servers or {}, (), "hash")


def exits_within(pid, timeout):
    with contextlib.closing(select.kqueue()) as kq:
        exit_event = select.kevent(
            pid, select.KQ_FILTER_PROC, select.KQ_EV_ADD | select.KQ_EV_ONESHOT, select.KQ_NOTE_EXIT
        )
        return bool(kq.control([exit_event], 1, timeout))


def pid_alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


class CommandHookTests(support.IsolatedCase):
    def setUp(self):
        self.root = temp_dir(self)
        self.state_dir = os.path.join(temp_dir(self), "demo", "")
        self.plugin = make_plugin(self.root)

    def run_hook(self, body, *, envelope=None, secrets=None, timeout=10.0):
        with open(os.path.join(self.root, "hook.py"), "w") as f:
            f.write(textwrap.dedent(body))
        hook = manifest.Hook(
            "brief.daily",
            0,
            "command",
            None,
            None,
            None,
            {},
            None,
            None,
            (sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"),
        )
        env = envelope or {"v": 1, "event": "brief.daily", "data": {"text": "Brief"}, "state_dir": self.state_dir}
        return command_hook.run_command(hook, self.plugin, env, secrets=secrets or {}, timeout=timeout)

    def test_envelope_on_stdin_and_json_line_back(self):
        out = self.run_hook("""
            import json, sys
            env = json.load(sys.stdin)
            print("progress line")
            print(json.dumps({"ok": True, "got": env["data"]["text"]}))
            print()
        """)
        self.assertEqual(out, {"ok": True, "got": "Brief"})
        self.assertEqual(os.stat(self.state_dir).st_mode & 0o777, 0o700)

    def test_cwd_is_plugin_dir_and_env_is_minimal(self):
        with mock.patch.dict(os.environ, {"LEAK_ME": "x", "TACITO_CONFIG": "/nowhere.json"}):
            out = self.run_hook(
                """
                import json, os
                print(json.dumps({"cwd": os.getcwd(), "env": dict(os.environ)}))
            """,
                secrets={"TOKEN": "t0k"},
            )
        self.assertEqual(os.path.realpath(out["cwd"]), self.root)
        self.assertNotIn("LEAK_ME", out["env"])
        self.assertNotIn("TACITO_CONFIG", out["env"])
        self.assertEqual(out["env"]["TOKEN"], "t0k")
        self.assertEqual(out["env"]["TACITO_PLUGIN_STATE_DIR"], self.state_dir)
        self.assertEqual(out["env"]["PATH"], os.environ["PATH"])

    def test_timeout_kills_process_group(self):
        pid_file = os.path.join(self.state_dir, "child.pid")
        start = time.monotonic()
        with self.assertRaises(runner.HookError) as ctx:
            self.run_hook(
                f"""
                import subprocess, sys
                child = subprocess.Popen([sys.executable, "-c", {BLOCK_FOREVER!r}])
                with open({pid_file!r}, "w") as f:
                    f.write(str(child.pid))
                {BLOCK_FOREVER}
            """,
                timeout=1,
            )
        self.assertLess(time.monotonic() - start, 5)
        self.assertIn("timed out", str(ctx.exception))
        with open(pid_file) as f:
            child = int(f.read())
        self.assertTrue(exits_within(child, 3))

    def test_output_over_limit_is_killed(self):
        with self.assertRaises(runner.HookError) as ctx:
            self.run_hook(f"""
                import sys
                sys.stdout.write("x" * 2_000_000)
                sys.stdout.flush()
                {BLOCK_FOREVER}
            """)
        self.assertEqual(str(ctx.exception), "output over 1 MB")

    def test_nonzero_exit(self):
        with self.assertRaises(runner.HookError) as ctx:
            self.run_hook(
                """
                import sys
                sys.stderr.write(sys.stdin.read())
                sys.exit(3)
            """,
                secrets={"TOKEN": "t0k"},
            )
        self.assertEqual(str(ctx.exception), "exit 3")

    def test_command_that_cannot_start(self):
        hook = manifest.Hook(
            "brief.daily", 0, "command", None, None, None, {}, None, None, ("${PLUGIN_ROOT}/missing-hook",)
        )
        env = {"v": 1, "event": "brief.daily", "data": {}, "state_dir": self.state_dir}
        with self.assertRaises(runner.HookError) as ctx:
            command_hook.run_command(hook, self.plugin, env, secrets={}, timeout=5)
        self.assertEqual(str(ctx.exception), "could not start (FileNotFoundError)")
        self.assertIsNone(ctx.exception.__cause__)

    def test_state_dir_that_cannot_be_created(self):
        blocker = os.path.join(temp_dir(self), "file")
        open(blocker, "w").close()
        hook = manifest.Hook(
            "brief.daily", 0, "command", None, None, None, {}, None, None, (sys.executable, "-c", "pass")
        )
        env = {"v": 1, "event": "brief.daily", "data": {}, "state_dir": os.path.join(blocker, "demo", "")}
        with self.assertRaises(runner.HookError) as ctx:
            command_hook.run_command(hook, self.plugin, env, secrets={}, timeout=5)
        self.assertTrue(str(ctx.exception).startswith("could not start ("))
        self.assertNotIn(blocker, str(ctx.exception))

    def test_grandchild_holding_stdout_does_not_time_out(self):
        pid_file = os.path.join(self.state_dir, "child.pid")
        start = time.monotonic()
        out = self.run_hook(
            f"""
            import json, subprocess, sys
            print(json.dumps({{"ok": True}}), flush=True)
            child = subprocess.Popen([sys.executable, "-c", {BLOCK_FOREVER!r}])
            with open({pid_file!r}, "w") as f:
                f.write(str(child.pid))
        """,
            timeout=10,
        )
        self.assertEqual(out, {"ok": True})
        self.assertLess(time.monotonic() - start, 5)
        with open(pid_file) as f:
            child = int(f.read())
        self.assertTrue(exits_within(child, 3))

    def test_ok_false_carries_error(self):
        with self.assertRaises(runner.HookError) as ctx:
            self.run_hook("""
                import json
                print(json.dumps({"ok": False, "error": "bad team " + "x" * 1000}))
            """)
        self.assertTrue(str(ctx.exception).startswith("bad team "))
        self.assertEqual(len(str(ctx.exception)), 300)

    def test_garbage_stdout(self):
        for body in (
            'print("not json")',
            'print("[1, 2]")',
            "pass",
            'import sys; sys.stdout.buffer.write(b"\\xff\\n")',
        ):
            with self.subTest(body=body), self.assertRaises(runner.HookError) as ctx:
                self.run_hook(body)
            self.assertNotIn("not json", str(ctx.exception))

    def test_brief_to_file_example(self):
        p = manifest.load_plugin(os.path.join(EXAMPLES, "brief-to-file"))
        [hook] = p.hooks_for("brief.daily")
        env = {"v": 1, "event": "brief.daily", "data": {"text": "Brief for Alice Martin"}, "state_dir": self.state_dir}
        self.assertEqual(command_hook.run_command(hook, p, env, secrets={}, timeout=30), {"ok": True})
        with open(os.path.join(self.state_dir, "brief.txt"), encoding="utf-8") as f:
            self.assertEqual(f.read(), "Brief for Alice Martin")


class McpSdkMissingTests(support.IsolatedCase):
    def test_missing_sdk_message(self):
        root = temp_dir(self)
        server = manifest.Server("fake", "stdio", sys.executable, ("-I", FAKE_SERVER), {}, None, {})
        with mock.patch.dict(sys.modules, {"mcp": None}):
            options = runner.ToolOptions(config={}, secrets={}, state_dir=os.path.join(root, "state"), timeout=10)
            results = runner.call_tools(
                make_plugin(root, {"fake": server}), server, [("echo", {}), ("echo", {})], options=options
            )
        self.assertEqual(len(results), 2)
        for r in results:
            self.assertIsInstance(r, runner.HookError)
            self.assertIn("uv sync --project pipeline", str(r))


@unittest.skipUnless(importlib.util.find_spec("mcp"), "needs: uv sync --project pipeline")
class McpToolTests(support.IsolatedCase):
    def setUp(self):
        self.root = temp_dir(self)
        self.state_dir = os.path.join(temp_dir(self), "demo")

    def options(self, *, secrets=None, timeout=20.0):
        return runner.ToolOptions(config={}, secrets=secrets or {}, state_dir=self.state_dir, timeout=timeout)

    def call(self, server, calls, *, secrets=None, timeout=20.0, total=None):
        p = make_plugin(self.root, {server.name: server})
        return runner.call_tools(p, server, calls, options=self.options(secrets=secrets, timeout=timeout), total=total)

    def stdio(self):
        return manifest.Server("fake", "stdio", sys.executable, ("-I", FAKE_SERVER), {}, None, {})

    def test_stdio_structured_result(self):
        payload = {"a": 1, "b": ["x"], "c": {"d": None}}
        self.assertEqual(self.call(self.stdio(), [("echo", {"payload": payload})]), [payload])

    def test_secret_reaches_server_env_only(self):
        with mock.patch.dict(os.environ, {"LEAK_ME": "x"}):
            results = self.call(
                self.stdio(),
                [
                    ("env_value", {"name": "TOKEN"}),
                    ("env_value", {"name": "LEAK_ME"}),
                    ("env_value", {"name": "TACITO_PLUGIN_STATE_DIR"}),
                ],
                secrets={"TOKEN": "t0k"},
            )
        self.assertEqual(results, [{"value": "t0k"}, {"value": None}, {"value": self.state_dir}])
        self.assertEqual(os.stat(self.state_dir).st_mode & 0o777, 0o700)

    def test_tool_error_becomes_hook_error(self):
        [err, ok] = self.call(self.stdio(), [("fail", {}), ("echo", {"payload": {"n": 1}})])
        self.assertIsInstance(err, runner.HookError)
        self.assertIn("tool failed on purpose", str(err))
        self.assertLessEqual(len(str(err)), 300)
        self.assertEqual(ok, {"n": 1})

    def test_text_result_rejected(self):
        [err] = self.call(self.stdio(), [("plain_text", {})])
        self.assertEqual(str(err), "tool returned no JSON object")

    def test_call_timeout(self):
        start = time.monotonic()
        [err, ok] = self.call(self.stdio(), [("slow", {"seconds": 5}), ("echo", {"payload": {"n": 2}})], timeout=1)
        self.assertIsInstance(err, runner.HookError)
        self.assertIn("timed out", str(err))
        self.assertIsInstance(ok, (dict, runner.HookError))
        self.assertLess(time.monotonic() - start, 5)

    def test_total_budget_bounds_the_whole_session(self):
        start = time.monotonic()
        results = self.call(self.stdio(), [("slow", {"seconds": 5}), ("echo", {"payload": {}})], total=2)
        self.assertEqual([str(r) for r in results], ["time budget exhausted"] * 2)
        self.assertLess(time.monotonic() - start, 5)

    def slow_call(self, *, timeout, total):
        server_pids, real = [], runner._tracked

        def recording(transport, pids):
            server_pids.append(pids)
            return real(transport, pids)

        start = time.monotonic()
        with mock.patch.object(runner, "_tracked", recording):
            results = self.call(self.stdio(), [("slow", {"seconds": 30})], timeout=timeout, total=total)
        self.assertLess(time.monotonic() - start, total + 2)
        [pids] = server_pids
        self.assertEqual(len(pids), 1)
        self.assertFalse(any(pid_alive(pid) for pid in pids))
        return [str(r) for r in results]

    def test_budget_spent_during_a_call_kills_the_server(self):
        self.assertEqual(self.slow_call(timeout=20, total=1), ["time budget exhausted"])

    def test_budget_spent_during_cleanup_kills_the_server(self):
        self.assertEqual(self.slow_call(timeout=1, total=2.5), ["timed out after 1 s"])

    def test_connection_failure_fails_every_call(self):
        server = manifest.Server("fake", "stdio", sys.executable, ("-I", "-c", "import sys; sys.exit(1)"), {}, None, {})
        results = self.call(server, [("echo", {}), ("echo", {})], timeout=5)
        self.assertEqual(len(results), 2)
        self.assertTrue(all(isinstance(r, runner.HookError) for r in results))
        self.assertIs(results[0], results[1])

    def test_http_sends_static_header(self):
        seen = []

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                seen.append(dict(self.headers))
                self.send_response(401)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, *args):
                pass

        httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(httpd.server_close)
        self.addCleanup(httpd.shutdown)
        url = f"http://127.0.0.1:{httpd.server_address[1]}/mcp"
        server = manifest.Server("fake", "http", None, (), {}, url, {"Authorization": "Bearer {{config.KEY}}"})
        [err] = self.call(server, [("echo", {})], secrets={"KEY": "k1"}, timeout=5)
        self.assertEqual(seen[0]["Authorization"], "Bearer k1")
        self.assertIsInstance(err, runner.HookError)
        self.assertNotIn("k1", str(err))

    def test_http_round_trip(self):
        port = start_http_fake(self)
        server = manifest.Server("fake", "http", None, (), {}, f"http://127.0.0.1:{port}/mcp", {})
        [out] = self.call(server, [("save_issue", {"title": "Send list", "team": "ENG"})])
        self.assertEqual(out["identifier"], "ACME-1")

    def test_issue_keys_example_server(self):
        p = manifest.load_plugin(os.path.join(EXAMPLES, "issue-keys"))
        server = dataclasses.replace(
            p.servers["keys"], command=sys.executable, args=("-I", os.path.join(p.root, "server.py"))
        )
        calls = [("card_for_key", {"key": "ACME-12", "speaker": "Bob Chen"})]
        [out] = runner.call_tools(p, server, calls, options=self.options())
        self.assertEqual(out["cards"][0]["id"], "ACME-12")
        self.assertEqual(out["cards"][0]["subtitle"], "Mentioned by Bob Chen")


class ToolErrorTests(support.IsolatedCase):
    def error(self, text):
        result = mock.Mock(is_error=True, content=[mock.Mock(type="text", text=text)] if text is not None else [])
        return str(tool_result.parse(result))

    def test_argument_echo_is_dropped(self):
        said = "Alice Martin said Acme is leaving"
        for text in (
            f"1 validation error for save_issue\ntitle\n  too long [type=x, input_value='{said}']",
            f"Invalid request, input_value='{said}', input_type=str",
            f"Bad call (arguments: {{'title': '{said}'}})",
            f"rejected; input={said}",
        ):
            with self.subTest(text=text):
                reason = self.error(text)
                self.assertTrue(reason.startswith("tool error: "), reason)
                self.assertNotIn("Alice", reason)
                self.assertNotIn("\n", reason)

    def test_first_line_is_truncated(self):
        self.assertEqual(self.error("x" * 500 + "\nsecond"), "tool error: " + "x" * tool_result.MAX_TOOL_ERROR)
        self.assertEqual(self.error("\n  quota exceeded  \nmore"), "tool error: quota exceeded")

    def test_no_text_is_a_generic_reason(self):
        for text in (None, "", "input_value='Alice Martin'"):
            self.assertEqual(self.error(text), "tool error")


class EnvAndTimeoutTests(support.IsolatedCase):
    def test_timeout_for(self):
        self.assertEqual(runner.timeout_for("live.segments"), 10.0)
        self.assertEqual(runner.timeout_for("brief.daily"), 120.0)

    def test_process_env(self):
        with mock.patch.dict(os.environ, {"LEAK_ME": "x", "HOME": "/home/you"}):
            env = launch.process_env({"TOKEN": "t"}, "/tmp/state/")
        self.assertEqual(env["HOME"], "/home/you")
        self.assertEqual((env["TOKEN"], env["TACITO_PLUGIN_STATE_DIR"]), ("t", "/tmp/state/"))
        self.assertNotIn("LEAK_ME", env)
        self.assertLessEqual(
            set(env), {"HOME", "LOGNAME", "PATH", "SHELL", "TERM", "USER", "TOKEN", "TACITO_PLUGIN_STATE_DIR"}
        )


if __name__ == "__main__":
    unittest.main()
