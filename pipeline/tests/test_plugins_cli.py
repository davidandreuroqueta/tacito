import contextlib
import importlib.util
import io
import json
import os
import shlex
import shutil
import sys
import unittest
from unittest import mock

import fake_keyring
from test_plugins_host import FAKE_SERVER, HostCase
from test_plugins_manifest import write_plugin

from tacito import (
    after,
    cli,
    platforms,
    storage,
)
from tacito.plugins import cli as plugin_cli
from tacito.plugins import manifest, sample, state

EXAMPLES = os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "plugins", "examples"
)
EXT = {
    "api": 1,
    "scopes": ["tasks"],
    "headers": {"web": {"Authorization": "Bearer hidden"}},
    "userConfig": {
        "TOKEN": {"type": "string", "title": "Token", "sensitive": True},
        "TEAM": {"type": "string", "title": "Team", "required": True},
    },
    "hooks": {
        "task.send": [
            {
                "type": "mcp_tool",
                "label": "Tracker",
                "server": "srv",
                "tool": "save_issue",
                "input": {"title": "{{task.text}}"},
            }
        ],
        "brief.daily": [{"type": "command", "command": ["${PLUGIN_ROOT}/hook.sh", "--fast"]}],
    },
}
SERVERS = {
    "srv": {
        "command": "uv",
        "args": ["run", "--script", "${PLUGIN_ROOT}/server.py"],
        "env": {"TRACKER_URL": "https://hidden.example"},
    },
    "web": {"type": "streamable-http", "url": "https://tracker.example/mcp"},
}


class CliCase(HostCase):
    def cli(self, *args, stdin=""):
        out, err = io.StringIO(), io.StringIO()
        with (
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
            mock.patch("sys.stdin", io.StringIO(stdin)),
        ):
            code = plugin_cli.main_plugins(list(args))
        lines = out.getvalue().splitlines()
        self.assertEqual(len(lines), 1, out.getvalue())
        return code, json.loads(lines[0]), err.getvalue()


class PluginCliTests(CliCase):
    def setUp(self):
        super().setUp()
        self.root = write_plugin(self.dir, "tracker", EXT, servers=SERVERS)
        os.makedirs(os.path.join(self.dir, "broken"))
        self.keyring = fake_keyring.install(self)

    def test_list_json_shape(self):
        code, out, _ = self.cli("list", "--json")
        self.assertEqual(code, 0)
        self.assertTrue(out["ok"])
        self.assertIsInstance(out["sdk"], bool)
        self.assertEqual(
            out["invalid"], [{"dir": os.path.join(self.dir, "broken"), "error": "plugin.json is not a regular file"}]
        )
        (p,) = out["plugins"]
        self.assertEqual(
            (p["name"], p["status"], p["scopes"], p["last_error"]), ("tracker", "disabled", ["tasks"], None)
        )
        self.assertEqual(p["hash"], manifest.load_plugin(self.root).manifest_hash)
        servers = {s["name"]: s for s in p["servers"]}
        data = os.path.join(self.data, "tracker")
        self.assertEqual(
            servers["srv"],
            {
                "name": "srv",
                "kind": "stdio",
                "url": None,
                "command": shlex.join(["uv", "run", "--script", f"{self.root}/server.py"]),
                "env": ["TOKEN", "TRACKER_URL"],
                "headers": [],
            },
        )
        self.assertEqual(
            servers["web"],
            {
                "name": "web",
                "kind": "http",
                "command": None,
                "url": "https://tracker.example/mcp",
                "env": [],
                "headers": ["Authorization"],
            },
        )
        self.assertNotIn("hidden", json.dumps(servers))
        self.assertNotIn(data, json.dumps(servers))
        hooks = {h["event"]: h for h in p["hooks"]}
        self.assertEqual(
            hooks["task.send"],
            {
                "event": "task.send",
                "index": 0,
                "kind": "mcp_tool",
                "label": "Tracker",
                "server": "srv",
                "tool": "save_issue",
                "input": '{\n  "title": "{{task.text}}"\n}',
                "match": None,
                "command": None,
                "env": [],
            },
        )
        self.assertEqual(hooks["brief.daily"]["command"], shlex.join([f"{self.root}/hook.sh", "--fast"]))
        self.assertEqual((hooks["brief.daily"]["input"], hooks["brief.daily"]["env"]), (None, ["TOKEN"]))
        fields = {f["key"]: f for f in p["user_config"]}
        self.assertEqual(
            fields["TOKEN"],
            {
                "key": "TOKEN",
                "type": "string",
                "title": "Token",
                "description": "",
                "sensitive": True,
                "required": False,
                "value": None,
                "set": False,
            },
        )
        self.assertEqual((fields["TEAM"]["value"], fields["TEAM"]["set"]), (None, False))

    def test_the_approval_shows_what_a_live_hook_looks_for(self):
        ext = {
            "scopes": ["segments"],
            "hooks": {"live.segments": [{"type": "mcp_tool", "server": "srv", "tool": "look", "match": "ACME-\\d+"}]},
        }
        write_plugin(self.dir, "keys", ext, servers=SERVERS)
        _, out, _ = self.cli("enable", "keys")
        (hook,) = out["approval"]["hooks"]
        self.assertEqual((hook["match"], hook["tool"], hook["input"]), ("ACME-\\d+", "look", None))

    def test_list_works_without_sdk(self):
        with mock.patch.dict(sys.modules, {"mcp": None}):
            code, out, _ = self.cli("list", "--json")
        self.assertEqual((code, out["sdk"], len(out["plugins"])), (0, False, 1))

    def test_enable_without_hash_returns_approval(self):
        code, out, _ = self.cli("enable", "tracker")
        self.assertEqual(code, 1)
        self.assertEqual((out["ok"], out["error"]), (False, "review the approval and pass --hash"))
        self.assertEqual(out["approval"]["name"], "tracker")
        self.assertEqual(out["approval"]["hooks"][0]["tool"], "save_issue")
        self.assertEqual(state.status(manifest.load_plugin(self.root)), "disabled")

    def test_enable_disable_round_trip(self):
        digest = manifest.load_plugin(self.root).manifest_hash
        code, out, _ = self.cli("enable", "tracker", "--hash", "0" * 64)
        self.assertEqual((code, out["ok"], out["approval"]["hash"]), (1, False, digest))
        self.assertEqual(
            self.cli("enable", "tracker", "--hash", digest)[:2],
            (0, {"ok": True, "name": "tracker", "status": "enabled"}),
        )
        self.assertEqual(self.cli("list")[1]["plugins"][0]["status"], "enabled")
        self.assertEqual(self.cli("disable", "tracker")[:2], (0, {"ok": True, "name": "tracker", "status": "disabled"}))
        self.assertEqual(state.status(manifest.load_plugin(self.root)), "disabled")

    def test_unknown_plugin_is_an_error(self):
        code, out, _ = self.cli("enable", "nope", "--hash", "x")
        self.assertEqual((code, out), (1, {"ok": False, "error": "unknown plugin nope"}))

    def test_config_reads_value_from_stdin(self):
        self.assertEqual(self.cli("config", "tracker", "TEAM", stdin="ENG\n")[:2], (0, {"ok": True}))
        fields = {f["key"]: f for f in self.cli("list")[1]["plugins"][0]["user_config"]}
        self.assertEqual((fields["TEAM"]["value"], fields["TEAM"]["set"]), ("ENG", True))
        self.assertEqual(self.cli("config", "tracker", "TEAM", "--unset")[:2], (0, {"ok": True}))
        fields = {f["key"]: f for f in self.cli("list")[1]["plugins"][0]["user_config"]}
        self.assertFalse(fields["TEAM"]["set"])

    def test_config_sensitive_value_goes_to_keychain_only(self):
        code, out, err = self.cli("config", "tracker", "TOKEN", stdin="t0k3n\n")
        self.assertEqual((code, out), (0, {"ok": True}))
        self.assertEqual(self.keyring.values(), {f"tacito/plugin/tracker/TOKEN|{platforms.account()}": "t0k3n"})
        self.assertNotIn("t0k3n", err)
        fields = {f["key"]: f for f in self.cli("list")[1]["plugins"][0]["user_config"]}
        self.assertEqual((fields["TOKEN"]["value"], fields["TOKEN"]["set"]), (None, True))

    def test_config_without_value_is_an_error(self):
        code, out, _ = self.cli("config", "tracker", "TEAM")
        self.assertEqual((code, out["ok"]), (1, False))

    def test_option_values_are_not_positionals(self):
        for args in (
            ("test", "brief-to-file", "--meeting", "X"),
            ("enable", "--hash", "abc"),
            ("test", "x", "--meeting"),
            ("config", "tracker"),
            ("disable",),
        ):
            with self.subTest(args=args):
                code, out, _ = self.cli(*args)
                self.assertEqual((code, out["ok"], out["error"]), (2, False, plugin_cli.USAGE))

    def test_internal_value_error_is_not_usage(self):
        with (
            mock.patch.dict(plugin_cli.COMMANDS, {"list": mock.Mock(side_effect=ValueError("boom"))}),
            self.assertRaises(ValueError),
        ):
            self.cli("list")

    def test_usage_error_is_json(self):
        code, out, _ = self.cli("frobnicate")
        self.assertEqual((code, out["ok"]), (2, False))


class PluginTestCommandTests(CliCase):
    def setUp(self):
        super().setUp()
        shutil.copytree(os.path.join(EXAMPLES, "brief-to-file"), os.path.join(self.dir, "brief-to-file"))
        self.p = manifest.load_plugin(os.path.join(self.dir, "brief-to-file"))

    def test_test_requires_enabled_plugin(self):
        code, out, _ = self.cli("test", "brief-to-file", "brief.daily")
        self.assertEqual((code, out["ok"]), (1, False))
        self.assertIn("not enabled", out["error"])

    def test_test_runs_example_envelope(self):
        state.enable(self.p, self.p.manifest_hash)
        code, out, _ = self.cli("test", "brief-to-file", "brief.daily")
        self.assertEqual(code, 0)
        self.assertEqual(
            out,
            {
                "ok": True,
                "event": "brief.daily",
                "results": [{"hook": 0, "ok": True, "error": None, "output": {"ok": True}}],
            },
        )
        with open(os.path.join(self.data, "brief-to-file", "brief.txt")) as f:
            self.assertEqual(f.read(), sample.EXAMPLE_DATA["text"])
        self.assertIsNone(state.last_error("brief-to-file"))

    def test_test_event_without_hooks_fails(self):
        state.enable(self.p, self.p.manifest_hash)
        code, out, _ = self.cli("test", "brief-to-file", "meeting.processed")
        self.assertEqual((code, out["ok"], out["results"]), (1, False, []))

    def task_plugin(self):
        ext = {
            "api": 1,
            "scopes": ["tasks", "segments"],
            "hooks": {
                "task.send": [
                    {
                        "type": "mcp_tool",
                        "label": "Fake",
                        "server": "fake",
                        "tool": "echo",
                        "input": {"payload": {"title": "{{task.text}}", "owner": "{{task.owner}}"}},
                    }
                ],
                "live.segments": [
                    {
                        "type": "mcp_tool",
                        "server": "fake",
                        "tool": "echo",
                        "match": "ACME-\\d+",
                        "input": {"payload": {"key": "{{match}}"}},
                    }
                ],
            },
        }
        root = write_plugin(
            self.dir, "fake", ext, servers={"fake": {"command": sys.executable, "args": ["-I", FAKE_SERVER]}}
        )
        p = manifest.load_plugin(root)
        state.enable(p, p.manifest_hash)

    def meeting(self):
        d = os.path.join(self.base, "2026-03-02_1000_Weekly")
        os.makedirs(d)
        storage.save_meta(d, {"title": "Weekly", "start": "2026-03-02T10:00:00+01:00"})
        after.save_summary(
            d,
            {
                "tasks": [
                    {"id": 1, "text": "Already done", "owner": "Sam Taylor", "done": True},
                    {"id": 2, "text": "Call Globex", "owner": "Bob Chen", "done": False},
                ]
            },
        )
        with open(os.path.join(d, "transcript.json"), "w") as f:
            json.dump([{"speaker": "Alice Martin", "start": 1.0, "end": 3.0, "text": "ACME-7 is late"}], f)
        return d

    @unittest.skipUnless(importlib.util.find_spec("mcp"), "needs: uv sync --project pipeline")
    def test_test_task_send_renders_task_templates(self):
        self.task_plugin()
        code, out, err = self.cli("test", "fake", "task.send")
        self.assertEqual((code, out["results"][0]["error"]), (0, None))
        self.assertEqual(out["results"][0]["output"], {"title": sample.EXAMPLE_TASKS[0]["text"], "owner": "Bob Chen"})
        self.assertIn("real call", err)
        code, out, _ = self.cli("test", "fake", "task.send", "--meeting", self.meeting())
        self.assertEqual(out["results"][0]["output"], {"title": "Call Globex", "owner": "Bob Chen"})

    @unittest.skipUnless(importlib.util.find_spec("mcp"), "needs: uv sync --project pipeline")
    def test_test_live_match_reads_the_meeting_transcript(self):
        self.task_plugin()
        code, out, _ = self.cli("test", "fake", "live.segments", "--meeting", self.meeting())
        self.assertEqual((code, [r["output"] for r in out["results"]]), (0, [{"key": "ACME-7"}]))

    def test_main_routes_plugins_command(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = cli.main(["plugins", "list", "--json"])
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out.getvalue())["plugins"][0]["name"], "brief-to-file")


if __name__ == "__main__":
    unittest.main()
