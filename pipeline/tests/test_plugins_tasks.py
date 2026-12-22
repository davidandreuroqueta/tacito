import contextlib
import importlib.util
import io
import json
import os
import shutil
import sys
import threading
import unittest
from unittest import mock

from test_plugins_host import FAKE_SERVER, HostCase, start_http_fake
from test_plugins_manifest import write_plugin

from tacito import (
    after,
    cli,
    config,
    files,
)
from tacito.plugins import cli as plugin_cli
from tacito.plugins import command_hook, host, manifest, runner, state
from tacito.plugins import tasks as plugin_tasks

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LINEAR = os.path.join(ROOT, "plugins", "linear")
SDK = unittest.skipUnless(importlib.util.find_spec("mcp"), "needs: uv sync --project pipeline")
TASKS = [
    {
        "id": 1,
        "text": "Send the factsheet to Acme",
        "owner": "Alice Martin",
        "due": "2026-03-06",
        "at_s": 312,
        "done": False,
        "links": {},
    },
    {
        "id": 2,
        "text": "Unblock ACME-12 with Globex",
        "owner": "Bob Chen",
        "due": None,
        "at_s": None,
        "done": False,
        "linear": "ACME-12",
        "linear_url": "https://x",
    },
    {"id": 3, "text": "Already done", "owner": None, "due": None, "at_s": None, "done": True, "links": {}},
]
TOOL_EXT = {
    "api": 1,
    "scopes": ["tasks"],
    "hooks": {
        "task.send": [
            {
                "type": "mcp_tool",
                "label": "Fake",
                "server": "fake",
                "tool": "save_issue",
                "input": {"title": "{{task.text}}", "team": "ENG"},
                "result": {"ref": "{{identifier}}", "url": "{{url}}"},
            }
        ]
    },
}
COMMAND_HOOK = {"type": "command", "command": [sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"]}
STDIO_FAKE = {"fake": {"command": sys.executable, "args": ["-I", FAKE_SERVER]}}
COMMAND = """
import json, sys
env = json.load(sys.stdin)
out = []
for t in env["data"]["tasks"]:
    if t["id"] == 1:
        out.append({"id": 1, "ref": "CMD-1", "url": "http://insecure.example/1"})
    else:
        out.append({"id": t["id"], "error": "rejected"})
print(json.dumps({"ok": True, "results": out}))
"""


class TasksCase(HostCase):
    def setUp(self):
        super().setUp()
        self.d = os.path.join(self.base, "2026-03-02_1000_Product committee")
        os.makedirs(self.d)
        with open(os.path.join(self.d, "meta.json"), "w") as f:
            json.dump({"titulo": "Product committee", "inicio": "2026-03-02T10:00:00+01:00"}, f)
        self.save([json.loads(json.dumps(t)) for t in TASKS])

    def save(self, tasks):
        after.save_summary(self.d, {"tasks": tasks})

    def tasks(self):
        return after.read_summary(self.d)["tasks"]


class LegacyLinksTests(TasksCase):
    def test_legacy_linear_fields_read_as_links(self):
        self.assertEqual(after.task_links(self.tasks()[1]), {"linear": {"ref": "ACME-12", "url": "https://x"}})
        self.assertEqual(
            after.task_links({"links": {"a": {"ref": "1", "url": None}}}), {"a": {"ref": "1", "url": None}}
        )
        self.assertEqual(after.task_links({}), {})

    def test_an_answer_with_an_odd_id_does_not_lose_the_others(self):
        answers = [{"id": [1], "ref": "X"}, {"id": {"n": 1}}, {"id": True, "ref": "Y"}, {"id": 2, "ref": "CMD-2"}]
        ext = {"api": 1, "scopes": ["tasks"], "hooks": {"task.send": [{**COMMAND_HOOK, "label": "Odd"}]}}
        p = self.plugin("odd", ext)
        self.save([{"id": n, "text": f"Task {n}", "done": False, "links": {}} for n in (1, 2)])
        with mock.patch.object(command_hook, "run_command", return_value={"ok": True, "results": answers}):
            out = plugin_tasks.send_tasks(self.d, p.name)
        self.assertEqual(out["sent"], [{"id": 2, "ref": "CMD-2", "url": None}])
        self.assertEqual(out["errors"], [{"id": 1, "error": "the command returned no result for this task"}])
        self.assertEqual(self.tasks()[1]["links"], {"odd": {"ref": "CMD-2", "url": None}})

    def test_legacy_linked_task_not_resent(self):
        self.plugin("linear", TOOL_EXT, servers=STDIO_FAKE)
        with mock.patch.object(runner, "call_tools") as calls:
            out = plugin_tasks.send_tasks(self.d, "linear", ids=[2])
        self.assertEqual((out["ok"], out["already"], out["sent"], out["errors"]), (True, [2], [], []))
        calls.assert_not_called()

    def test_unknown_id_and_disabled_plugin(self):
        self.assertEqual(plugin_tasks.send_tasks(self.d, "nope")["ok"], False)
        self.plugin("off", TOOL_EXT, servers=STDIO_FAKE, enable=False)
        out = plugin_tasks.send_tasks(self.d, "off")
        self.assertEqual((out["ok"], out["error"]), (False, "plugin off is not enabled"))
        self.plugin("plain")
        self.assertIn("no task.send hook", plugin_tasks.send_tasks(self.d, "plain")["error"])
        self.assertIn("no task.send hook", plugin_tasks.send_tasks(self.d, "plain", hook_index=3)["error"])
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)
        out = plugin_tasks.send_tasks(self.d, "fake", ids=[9])
        self.assertEqual((out["ok"], out["errors"], out["sent"]), (False, [{"id": 9, "error": "task not found"}], []))


class SendTests(TasksCase):
    def test_mapping_without_ref_reports_keys(self):
        ext = json.loads(json.dumps(TOOL_EXT))
        ext["hooks"]["task.send"][0]["result"] = {"ref": "{{nope}}"}
        self.plugin("fake", ext, servers=STDIO_FAKE)
        with mock.patch.object(runner, "call_tools", return_value=[{"issue": "ACME-9", "secret": "Alice Martin"}]):
            out = plugin_tasks.send_tasks(self.d, "fake", ids=[1])
        self.assertEqual(
            out["errors"], [{"id": 1, "error": "result mapping gave no ref (response keys: issue, secret)"}]
        )
        self.assertNotIn("Alice", json.dumps(out))
        self.assertEqual(self.tasks()[0]["links"], {})

    def test_command_hook_results_per_task(self):
        ext = {
            "api": 1,
            "scopes": ["tasks"],
            "hooks": {
                "task.send": [
                    {"type": "command", "label": "Cmd", "command": [sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"]}
                ]
            },
        }
        root = write_plugin(self.dir, "cmd", ext)
        with open(os.path.join(root, "hook.py"), "w") as f:
            f.write(COMMAND)
        p = manifest.load_plugin(root)
        state.enable(p, p.manifest_hash)
        self.save([dict(TASKS[0], links={}), dict(TASKS[2], done=False, links={})])
        out = plugin_tasks.send_tasks(self.d, "cmd")
        self.assertEqual(out["sent"], [{"id": 1, "ref": "CMD-1", "url": None}])
        self.assertEqual(out["errors"], [{"id": 3, "error": "rejected"}])
        self.assertFalse(out["ok"])
        self.assertEqual(self.tasks()[0]["links"], {"cmd": {"ref": "CMD-1", "url": None}})
        self.assertEqual(self.tasks()[1]["links"], {})

    def test_link_is_saved_before_the_next_task_is_sent(self):
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)
        answers = iter([[{"identifier": "A-1", "url": "https://tracker.example/A-1"}], KeyboardInterrupt()])

        def call(*args, **kwargs):
            answer = next(answers)
            if isinstance(answer, BaseException):
                raise answer
            return answer

        with mock.patch.object(runner, "call_tools", side_effect=call), self.assertRaises(KeyboardInterrupt):
            plugin_tasks.send_tasks(self.d, "fake", ids=[1, 2])
        first, second = self.tasks()[:2]
        self.assertEqual(first["links"], {"fake": {"ref": "A-1", "url": "https://tracker.example/A-1"}})
        self.assertNotIn("fake", after.task_links(second))
        with mock.patch.object(runner, "call_tools", return_value=[{"identifier": "A-2", "url": None}]) as calls:
            out = plugin_tasks.send_tasks(self.d, "fake", ids=[1, 2])
        self.assertEqual((out["already"], [s["id"] for s in out["sent"]], calls.call_count), ([1], [2], 1))

    def test_concurrent_sends_of_one_task_create_one_link(self):
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)
        inside, release, calls = threading.Event(), threading.Event(), []

        def call(*args, **kwargs):
            calls.append(args[2])
            inside.set()
            self.assertTrue(release.wait(10))
            return [{"identifier": f"A-{len(calls)}", "url": None}]

        results = []
        with mock.patch.object(runner, "call_tools", side_effect=call):
            first = threading.Thread(target=lambda: results.append(plugin_tasks.send_tasks(self.d, "fake", ids=[1])))
            first.start()
            self.assertTrue(inside.wait(10))
            second = threading.Thread(target=lambda: results.append(plugin_tasks.send_tasks(self.d, "fake", ids=[1])))
            second.start()
            release.set()
            first.join(10)
            second.join(10)
        self.assertEqual(len(calls), 1)
        self.assertEqual(sorted((len(r["sent"]), r["already"]) for r in results), [(0, [1]), (1, [])])
        self.assertEqual(self.tasks()[0]["links"], {"fake": {"ref": "A-1", "url": None}})

    def test_marking_a_task_done_does_not_wait_for_the_plugin(self):
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)
        lock_was_free = []

        def call(*args, **kwargs):
            with files.file_lock(os.path.join(self.d, ".summary.lock"), timeout=0.2) as held:
                lock_was_free.append(held)
            after.mark_task(self.d, 3, False)
            return [{"identifier": "A-1", "url": None}]

        with mock.patch.object(runner, "call_tools", side_effect=call):
            out = plugin_tasks.send_tasks(self.d, "fake", ids=[1])
        self.assertEqual((lock_was_free, [s["id"] for s in out["sent"]]), ([True], [1]))
        first, _, third = self.tasks()
        self.assertEqual((first["links"], third["done"]), ({"fake": {"ref": "A-1", "url": None}}, False))

    def test_a_task_removed_while_sending_is_an_error(self):
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)

        def call(*args, **kwargs):
            self.save([dict(TASKS[2])])
            return [{"identifier": "A-1", "url": None}]

        with mock.patch.object(runner, "call_tools", side_effect=call):
            out = plugin_tasks.send_tasks(self.d, "fake", ids=[1])
        self.assertEqual(out["errors"], [{"id": 1, "error": "sent, but the task is no longer in summary.json"}])

    def test_the_link_follows_its_task_when_the_summary_is_renumbered_while_sending(self):
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)

        def call(*args, **kwargs):
            self.save([dict(TASKS[2], id=1, links={}), dict(TASKS[0], id=2, links={})])
            return [{"identifier": "A-1", "url": None}]

        with mock.patch.object(runner, "call_tools", side_effect=call):
            out = plugin_tasks.send_tasks(self.d, "fake", ids=[1])
        self.assertEqual(out["errors"], [])
        self.assertEqual([t["links"] for t in self.tasks()], [{}, {"fake": {"ref": "A-1", "url": None}}])

    def test_repeated_ids_send_once(self):
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)
        with mock.patch.object(runner, "call_tools", return_value=[{"identifier": "A-1", "url": None}]) as calls:
            out = plugin_tasks.send_tasks(self.d, "fake", ids=[1, 1])
        self.assertEqual(([s["id"] for s in out["sent"]], out["already"], calls.call_count), ([1], [], 1))

    def test_repeated_ids_send_once_command(self):
        ext = {
            "api": 1,
            "scopes": ["tasks"],
            "hooks": {
                "task.send": [
                    {"type": "command", "label": "Cmd", "command": [sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"]}
                ]
            },
        }
        root = write_plugin(self.dir, "cmd", ext)
        with open(os.path.join(root, "hook.py"), "w") as f:
            f.write(COMMAND)
        p = manifest.load_plugin(root)
        state.enable(p, p.manifest_hash)
        with mock.patch.object(host, "run_safely", wraps=host.run_safely) as run:
            out = plugin_tasks.send_tasks(self.d, "cmd", ids=[1, 1])
        self.assertEqual(([s["id"] for s in out["sent"]], out["errors"], run.call_count), ([1], [], 1))

    @SDK
    def test_send_writes_links_and_drops_legacy_keys(self):
        self.plugin("fake", TOOL_EXT, servers=STDIO_FAKE)
        out = plugin_tasks.send_tasks(self.d, "fake", ids=[1, 2])
        self.assertEqual(out["already"], [])
        self.assertEqual([s["id"] for s in out["sent"]], [1, 2])
        t2 = self.tasks()[1]
        self.assertEqual(set(t2["links"]), {"fake", "linear"})
        self.assertNotIn("linear", t2)


@SDK
class LinearPluginTests(TasksCase):
    def setUp(self):
        super().setUp()
        self.addCleanup(os.environ.pop, "TEST_LINEAR_KEY", None)
        os.environ["TEST_LINEAR_KEY"] = "lin_test_key"

    def test_linear_manifest_is_valid(self):
        a, b = manifest.load_plugin(LINEAR), manifest.load_plugin(LINEAR)
        self.assertEqual(
            (a.name, a.scopes, a.servers["linear"].url),
            ("linear", ("meeting.meta", "tasks"), "https://mcp.linear.app/mcp"),
        )
        self.assertEqual(a.manifest_hash, b.manifest_hash)
        self.assertEqual([(h.label, h.tool) for h in a.hooks_for("task.send")], [("Linear", "save_issue")])

    def test_send_with_linear_manifest_against_fake_server(self):
        port = start_http_fake(self)
        shutil.copytree(LINEAR, os.path.join(self.dir, "linear"))
        mcp_path = os.path.join(self.dir, "linear", "mcp.json")
        with open(mcp_path) as f:
            mcp = json.load(f)
        mcp["mcpServers"]["linear"]["url"] = f"http://127.0.0.1:{port}/mcp"
        with open(mcp_path, "w") as f:
            json.dump(mcp, f)
        p = manifest.load_plugin(os.path.join(self.dir, "linear"))
        state.enable(p, p.manifest_hash)
        state.set_config(p, "TEAM", "ENG")
        with mock.patch.dict(
            config.current()["plugins"], {"secrets": {"linear": {"LINEAR_API_KEY": "TEST_LINEAR_KEY"}}}
        ):
            out = plugin_tasks.send_tasks(self.d, "linear", ids=[1])
            again = plugin_tasks.send_tasks(self.d, "linear", ids=[1])
        self.assertEqual(out["sent"], [{"id": 1, "ref": "ACME-1", "url": "https://linear.example/issue/ACME-1"}])
        self.assertEqual(self.tasks()[0]["links"]["linear"]["ref"], "ACME-1")
        self.assertEqual((again["sent"], again["already"]), ([], [1]))


class TasksCliTests(TasksCase):
    def cli(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = plugin_cli.main_tasks(list(args))
        return code, json.loads(out.getvalue())

    def test_usage_errors(self):
        for args in (
            ("send",),
            ("send", self.d),
            ("nope", self.d, "--plugin", "x"),
            ("send", self.d, "--plugin", "x", "--ids", "1;2"),
            ("send", self.d, "--plugin", "x", "--hook", "a"),
            ("send", self.base, "--plugin", "x"),
        ):
            with self.subTest(args=args):
                code, out = self.cli(*args)
                self.assertEqual((code, out["ok"], out["error"]), (2, False, plugin_cli.TASKS_USAGE))

    def test_send_through_cli(self):
        code, out = self.cli("send", self.d, "--plugin", "off")
        self.assertEqual((code, out["ok"]), (1, False))
        with mock.patch.object(plugin_tasks, "send_tasks", return_value={"ok": True, "sent": []}) as send:
            code, out = self.cli("send", self.d, "--plugin", "p", "--hook", "1", "--ids", "1,2")
        self.assertEqual((code, out["ok"]), (0, True))
        send.assert_called_once_with(self.d, "p", hook_index=1, ids=[1, 2])

    def test_main_routes_tasks(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(cli.main(["tasks", "send"]), 2)


if __name__ == "__main__":
    unittest.main()
