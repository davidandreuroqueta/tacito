import contextlib
import importlib.metadata
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

import support
from test_plugins_manifest import write_plugin

from tacito import (
    config,
    doctor,
)
from tacito.plugins import host, launch, manifest, meeting_id, runner, state

HERE = os.path.dirname(os.path.abspath(__file__))
FAKE_SERVER = os.path.join(HERE, "fake_mcp_server.py")
WITNESS = """
import json, os, sys
env = json.load(sys.stdin)
code = int(open("code").read()) if os.path.exists("code") else 0
with open(os.path.join(env["state_dir"], "ran.json"), "w") as f:
    json.dump(env, f)
sys.exit(code) if code else print(json.dumps({"ok": True, "n": 1}))
"""


def start_http_fake(case):
    proc = subprocess.Popen(
        [sys.executable, "-I", FAKE_SERVER, "--http"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True
    )
    case.addCleanup(proc.wait)
    case.addCleanup(proc.stdout.close)
    case.addCleanup(proc.terminate)
    port = proc.stdout.readline().strip()
    case.assertTrue(port.isdigit(), "fake MCP server did not start")
    return int(port)


def command_ext(event="brief.daily", scopes=("summary",), argv=None):
    hook = {"type": "command", "command": argv or [sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"]}
    return {"api": 1, "scopes": list(scopes), "hooks": {event: [hook]}}


class HostCase(support.IsolatedCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = os.path.realpath(tmp.name)
        self.dir = os.path.join(self.base, "plugins")
        self.data = os.path.join(self.base, "data")
        patch = mock.patch.dict(
            config.current()["plugins"],
            {
                "dir": self.dir,
                "state": os.path.join(self.base, "state.json"),
                "data": self.data,
                "secrets": {},
                "inline": None,
            },
        )
        patch.start()
        self.addCleanup(patch.stop)
        config_path = mock.patch.dict(os.environ, {"TACITO_CONFIG": os.path.join(self.base, "config.json")})
        config_path.start()
        self.addCleanup(config_path.stop)

    def plugin(self, name, ext=None, *, servers=None, enable=True):
        root = write_plugin(self.dir, name, ext or command_ext(), servers=servers)
        with open(os.path.join(root, "hook.py"), "w") as f:
            f.write(WITNESS)
        p = manifest.load_plugin(root)
        if enable:
            state.enable(p, p.manifest_hash)
        return p

    def ran(self, name):
        path = os.path.join(self.data, name, "ran.json")
        if not os.path.exists(path):
            return None
        with open(path) as f:
            return json.load(f)


class DispatchTests(HostCase):
    def test_dispatch_skips_disabled_and_changed(self):
        a = self.plugin("a")
        b = self.plugin("b", enable=False)
        self.plugin("c")
        write_plugin(self.dir, "c", command_ext(scopes=("summary", "tasks")))
        c = manifest.load_plugin(os.path.join(self.dir, "c"))
        outcomes = host.dispatch("brief.daily", meeting_dir=None, data={"text": "Brief"}, plugins=[a, b, c])
        self.assertEqual([(o.plugin, o.ok) for o in outcomes], [("a", True)])
        self.assertEqual(self.ran("a")["data"], {"text": "Brief"})
        self.assertIsNone(self.ran("b"))
        self.assertIsNone(self.ran("c"))
        self.assertEqual(state.status(c), "needs_approval")
        self.assertEqual([o.plugin for o in host.dispatch("brief.daily", meeting_dir=None, data={})], ["a"])

    def test_failing_hook_does_not_stop_others_and_records_error(self):
        a, b = self.plugin("a"), self.plugin("b")
        with open(os.path.join(a.root, "code"), "w") as f:
            f.write("3")
        outcomes = host.dispatch("brief.daily", meeting_dir=None, data={"text": "Brief"}, plugins=[a, b])
        self.assertEqual([(o.plugin, o.ok, o.error) for o in outcomes], [("a", False, "exit 3"), ("b", True, None)])
        self.assertEqual(outcomes[1].output, {"ok": True, "n": 1})
        err = state.last_error("a")
        self.assertEqual((err["event"], err["error"]), ("brief.daily", "exit 3"))
        self.assertIn("at", err)
        self.assertIsNone(state.last_error("b"))
        os.remove(os.path.join(a.root, "code"))
        host.dispatch("brief.daily", meeting_dir=None, data={}, plugins=[a])
        self.assertIsNone(state.last_error("a"))

    def test_dispatch_never_raises(self):
        a = self.plugin("a")
        with mock.patch.object(host, "run_hook", side_effect=RuntimeError("payload Alice Martin said")):
            outcomes = host.dispatch("brief.daily", meeting_dir=None, data={}, plugins=[a])
        self.assertEqual([(o.ok, o.error) for o in outcomes], [(False, "unexpected error (RuntimeError)")])
        self.assertEqual(state.last_error("a")["error"], "unexpected error (RuntimeError)")

    def test_unexpected_popen_error_is_sanitised_and_others_run(self):
        bad = self.plugin("bad", command_ext(argv=[sys.executable, "-c", "print(1)\x00secret"]))
        good = self.plugin("good")
        outcomes = host.dispatch("brief.daily", meeting_dir=None, data={}, plugins=[bad, good])
        self.assertEqual(
            [(o.plugin, o.ok, o.error) for o in outcomes],
            [("bad", False, "unexpected error (ValueError)"), ("good", True, None)],
        )

    def test_state_write_failure_does_not_raise(self):
        a = self.plugin("a")
        err = io.StringIO()
        with (
            mock.patch.object(state, "record_result", side_effect=OSError("disk full")),
            contextlib.redirect_stderr(err),
        ):
            outcomes = host.dispatch("brief.daily", meeting_dir=None, data={}, plugins=[a])
        self.assertTrue(outcomes[0].ok)
        self.assertEqual(err.getvalue(), "plugins: could not record the result of a (OSError)\n")

    def test_wrong_typed_config_never_raises(self):
        a = self.plugin("a")
        for key, plugins in (("dir", None), ("state", None), ("state", [a])):
            with self.subTest(key=key, plugins=plugins):
                err = io.StringIO()
                with mock.patch.dict(config.current()["plugins"], {key: 7}), contextlib.redirect_stderr(err):
                    self.assertEqual(host.dispatch("brief.daily", meeting_dir=None, data={}, plugins=plugins), [])
                self.assertEqual(err.getvalue(), "plugins: could not list plugins (TypeError)\n")
        err = io.StringIO()
        with (
            mock.patch.object(state, "record_result", side_effect=TypeError("payload Alice Martin")),
            contextlib.redirect_stderr(err),
        ):
            outcomes = host.dispatch("brief.daily", meeting_dir=None, data={}, plugins=[a])
        self.assertTrue(outcomes[0].ok)
        self.assertEqual(err.getvalue(), "plugins: could not record the result of a (TypeError)\n")

    def test_missing_sdk_keeps_dispatch_alive(self):
        ext = {
            "api": 1,
            "scopes": [],
            "hooks": {
                "brief.daily": [
                    {"type": "mcp_tool", "server": "fake", "tool": "echo", "input": {"payload": {}}},
                    {"type": "command", "command": [sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"]},
                ]
            },
        }
        p = self.plugin("a", ext, servers={"fake": {"command": sys.executable, "args": [FAKE_SERVER]}})
        with mock.patch.dict(sys.modules, {"mcp": None}):
            outcomes = host.dispatch("brief.daily", meeting_dir=None, data={}, plugins=[p])
        self.assertEqual([(o.hook, o.ok) for o in outcomes], [(0, False), (1, True)])
        self.assertIn("uv sync --project pipeline", outcomes[0].error)
        self.assertIn("uv sync", state.last_error("a")["error"])

    def test_inline_plugin_runs_without_approval(self):
        config.current()["plugins"]["inline"] = {
            "scopes": ["summary"],
            "hooks": {
                "brief.daily": [
                    {
                        "type": "command",
                        "command": [
                            sys.executable,
                            "-I",
                            "-c",
                            "import json,sys; json.load(sys.stdin); print('{\"ok\": true}')",
                        ],
                    }
                ]
            },
        }
        outcomes = host.dispatch("brief.daily", meeting_dir=None, data={"text": "Brief"})
        self.assertEqual([(o.plugin, o.ok, o.output) for o in outcomes], [("config", True, {"ok": True})])

    def test_meeting_block_respects_scopes(self):
        meeting = os.path.join(self.base, "2026-03-02_1000_Product committee")
        os.makedirs(meeting)
        with open(os.path.join(meeting, "meta.json"), "w") as f:
            json.dump(
                {
                    "titulo": "Product committee",
                    "inicio": "2026-03-02T10:00:00+01:00",
                    "app": "Teams",
                    "participantes": ["Alice Martin"],
                },
                f,
            )
        plain = self.plugin("plain", command_ext(event="meeting.processed"))
        meta = self.plugin("meta", command_ext(event="meeting.processed", scopes=("meeting.meta",)))
        host.dispatch("meeting.processed", meeting_dir=meeting, data={}, plugins=[plain, meta])
        self.assertEqual(
            self.ran("plain")["meeting"],
            {"id": meeting_id.opaque_meeting_id("2026-03-02_1000_Product committee", "plain")},
        )
        self.assertEqual(self.ran("meta")["meeting"]["title"], "Product committee")
        self.assertEqual(self.ran("meta")["meeting"]["id"], "2026-03-02_1000_Product committee")


class DoctorTests(HostCase):
    def test_doctor_line_flags_missing_sdk_only_when_needed(self):
        missing = mock.patch.object(
            importlib.metadata, "version", side_effect=importlib.metadata.PackageNotFoundError("mcp")
        )
        self.plugin("a")
        with missing:
            self.assertEqual(doctor.plugins_check(), (True, "plugins: SDK mcp not installed · 1 enabled"))
        ext = {
            "api": 1,
            "scopes": [],
            "hooks": {"brief.daily": [{"type": "mcp_tool", "server": "fake", "tool": "echo"}]},
        }
        self.plugin("m", ext, servers={"fake": {"command": sys.executable, "args": [FAKE_SERVER]}})
        with missing:
            self.assertEqual(doctor.plugins_check(), (False, "plugins: SDK mcp not installed · 2 enabled"))
        with mock.patch.object(importlib.metadata, "version", return_value="2.3.0"):
            self.assertEqual(doctor.plugins_check(), (True, "plugins: SDK mcp 2.3.0 · 2 enabled"))


class RunHookTests(HostCase):
    def mcp_plugin(self, scopes=(), result=None):
        hook = {
            "type": "mcp_tool",
            "server": "fake",
            "tool": "echo",
            "input": {"payload": {"key": "{{match}}", "text": "{{data.text}}"}},
        }
        if result is not None:
            hook["result"] = result
        ext = {"api": 1, "scopes": list(scopes), "hooks": {"live.segments": [hook]}}
        p = self.plugin("m", ext, servers={"fake": {"command": sys.executable, "args": [FAKE_SERVER]}})
        return p, p.hooks[0]

    def test_calls_are_capped_per_hook(self):
        p, hook = self.mcp_plugin(scopes=("segments",))
        seen = []

        def fake_call_tools(plugin, server, calls, **kw):
            seen.extend(calls)
            return [{"i": i} for i in range(len(calls))]

        contexts = [{"match": f"ACME-{i}"} for i in range(host.MAX_CALLS_PER_HOOK + 30)]
        with mock.patch.object(runner, "call_tools", fake_call_tools):
            out = host.run_hook(p, hook, meeting=None, data={}, extra_contexts=contexts)
        self.assertEqual(len(seen), host.MAX_CALLS_PER_HOOK)
        self.assertEqual(len(out), host.MAX_CALLS_PER_HOOK)
        self.assertEqual(seen[0], ("echo", {"payload": {"key": "ACME-0"}}))

    def test_extra_contexts_follow_scopes(self):
        p, hook = self.mcp_plugin(scopes=())
        seen = []
        with mock.patch.object(runner, "call_tools", lambda pl, s, calls, **kw: seen.extend(calls) or [{}]):
            host.run_hook(p, hook, meeting=None, data={}, extra_contexts=[{"match": "ACME-12", "config": {"X": 1}}])
        self.assertEqual(seen, [("echo", {"payload": {}})])

    def test_a_failed_call_does_not_discard_the_others(self):
        p, hook = self.mcp_plugin(scopes=("segments",))
        results = [{"n": 1}, runner.HookError("timed out after 10 s"), launch.AnswerError("tool error: not found")]
        contexts = [{"match": f"A-{n}"} for n in range(1, 4)]
        with mock.patch.object(runner, "call_tools", lambda *a, **kw: results):
            outcomes = host.run_safely(p, hook, meeting=None, data={}, extra_contexts=contexts)
        self.assertEqual(
            [(o.ok, o.answered, o.error, o.output) for o in outcomes],
            [
                (True, True, None, {"n": 1}),
                (False, False, "timed out after 10 s", {}),
                (False, True, "tool error: not found", {}),
            ],
        )

    def test_match_contexts_dedupe_and_keep_first_segment(self):
        p, hook = self.mcp_plugin()
        hook = manifest.Hook(hook.event, 0, "mcp_tool", None, "fake", "echo", {}, None, r"\b[A-Z]+-\d+\b", ())
        segments = [
            {"speaker": "Alice Martin", "start": 1, "text": "ACME-12 and ACME-12"},
            {"speaker": "Bob Chen", "start": 9, "text": "ACME-12 again, OPS-7"},
        ]
        contexts = host.match_contexts(hook, segments)
        self.assertEqual(
            [(c["match"], c["segment"]["speaker"]) for c in contexts],
            [("ACME-12", "Alice Martin"), ("OPS-7", "Bob Chen")],
        )

    @unittest.skipUnless(importlib.util.find_spec("mcp"), "needs: uv sync --project pipeline")
    def test_mcp_hook_renders_input_and_maps_result(self):
        p, hook = self.mcp_plugin(scopes=("segments", "summary"), result={"got": "{{key}}", "text": "{{text}}"})
        out = host.run_hook(
            p, hook, meeting=None, data={"text": "Brief"}, extra_contexts=[{"match": "ACME-12"}, {"match": "OPS-7"}]
        )
        self.assertEqual(out, [{"got": "ACME-12", "text": "Brief"}, {"got": "OPS-7", "text": "Brief"}])


if __name__ == "__main__":
    unittest.main()
