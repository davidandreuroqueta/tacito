import contextlib
import io
import json
import os
import shutil
import unittest
from unittest import mock

import support
from test_brief import TemporaryIndex

from tacito import files, mcp_activity, mcp_server


def clear_activity(test: unittest.TestCase) -> None:
    folder = os.path.dirname(mcp_activity.log_path())
    shutil.rmtree(folder, ignore_errors=True)
    test.addCleanup(shutil.rmtree, folder, ignore_errors=True)


def initialize(ident: int, client_info: object) -> dict:
    params = {"protocolVersion": "2025-06-18"}
    if client_info is not None:
        params["clientInfo"] = client_info
    return {"jsonrpc": "2.0", "id": ident, "method": "initialize", "params": params}


def tool_call(ident: int, name: object, arguments: dict) -> dict:
    return {"jsonrpc": "2.0", "id": ident, "method": "tools/call", "params": {"name": name, "arguments": arguments}}


class ActivityThroughServerTests(TemporaryIndex):
    def setUp(self):
        super().setUp()
        clear_activity(self)
        self.sources = mcp_server.Sources(self.index_path, self.root)

    def converse(self, *messages):
        lines = b"\n".join(json.dumps(m).encode() for m in messages) + b"\n"
        output, errors = io.StringIO(), io.StringIO()
        with contextlib.redirect_stderr(errors):
            mcp_server.serve(self.sources, io.BytesIO(lines), output)
        return [json.loads(x) for x in output.getvalue().splitlines()], errors.getvalue()

    def test_a_session_and_its_tool_calls_are_counted_without_arguments(self):
        replies, _ = self.converse(
            initialize(1, {"name": "claude-code", "version": "2.1.0"}),
            tool_call(2, "search_meetings", {"query": "Globex secret plan"}),
            tool_call(3, "search_meetings", {"query": "Acme"}),
            tool_call(4, "person", {"name": "Alice Martin"}),
            tool_call(5, "delete_everything", {}),
        )
        self.assertEqual(len(replies), 5)
        entry = mcp_activity.load()["claude-code"]
        self.assertEqual(entry["version"], "2.1.0")
        self.assertEqual((entry["sessions"], entry["calls"]), (1, 3))
        self.assertEqual(entry["tools"], {"search_meetings": 2, "person": 1})
        self.assertEqual(entry["first_seen"][:4], entry["last_seen"][:4])
        self.assertRegex(entry["last_seen"], r"[+-]\d\d:\d\d$")
        with open(mcp_activity.log_path(), encoding="utf-8") as f:
            text = f.read()
        self.assertNotIn("Globex", text)
        self.assertNotIn("Alice", text)

    def test_sessions_add_up_and_the_version_follows_the_latest(self):
        self.converse(initialize(1, {"name": "Visual Studio Code", "version": "1.99"}))
        self.converse(initialize(1, {"name": "Visual Studio Code", "version": "1.100"}))
        entry = mcp_activity.load()["Visual Studio Code"]
        self.assertEqual((entry["sessions"], entry["version"]), (2, "1.100"))

    def test_missing_or_odd_client_info_counts_as_unknown_and_long_names_are_cut(self):
        self.converse(initialize(1, None), tool_call(2, "open_tasks", {}))
        self.converse(initialize(1, {"name": 7, "version": ["x"]}))
        self.converse(initialize(1, {"name": "x" * 300}))
        clients = mcp_activity.load()
        self.assertEqual((clients["unknown"]["sessions"], clients["unknown"]["calls"]), (2, 1))
        self.assertIsNone(clients["unknown"]["version"])
        self.assertIn("x" * mcp_activity.MAX_TEXT, clients)

    def test_a_tool_call_before_initialize_is_recorded_as_unknown(self):
        self.converse(tool_call(1, "open_tasks", {}))
        self.assertEqual(mcp_activity.load()["unknown"]["calls"], 1)

    def test_a_write_failure_never_breaks_the_server_and_is_logged_once(self):
        with mock.patch.object(files, "write_json_atomic", side_effect=OSError("disk full")):
            replies, errors = self.converse(
                initialize(1, {"name": "codex-mcp-client"}),
                tool_call(2, "open_tasks", {}),
                {"jsonrpc": "2.0", "id": 3, "method": "ping"},
            )
        self.assertEqual([r.get("error") for r in replies], [None, None, None])
        self.assertEqual(errors.count("activity log not written"), 1)

    def test_a_held_lock_skips_the_record_without_breaking_the_server(self):
        os.makedirs(os.path.dirname(mcp_activity.log_path()), exist_ok=True)
        with (
            mock.patch.object(mcp_activity, "LOCK_TIMEOUT_S", 0.0),
            files.file_lock(mcp_activity.log_path() + ".lock") as held,
        ):
            self.assertTrue(held)
            replies, errors = self.converse(initialize(1, {"name": "cursor-vscode"}))
        self.assertNotIn("error", replies[0])
        self.assertIn("TimeoutError", errors)
        self.assertEqual(mcp_activity.load(), {})


class ActivityFileTests(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        clear_activity(self)

    def write(self, doc) -> None:
        os.makedirs(os.path.dirname(mcp_activity.log_path()), exist_ok=True)
        with open(mcp_activity.log_path(), "w", encoding="utf-8") as f:
            f.write(doc if isinstance(doc, str) else json.dumps(doc))

    def test_missing_invalid_or_odd_files_read_as_empty(self):
        self.assertEqual(mcp_activity.load(), {})
        for doc in ("not json", [], {"clients": []}):
            self.write(doc)
            self.assertEqual(mcp_activity.load(), {})
        self.write({"clients": {"a": "x", "b": {"name": "b"}}})
        self.assertEqual(list(mcp_activity.load()), ["b"])

    def test_a_damaged_entry_is_repaired_on_the_next_record(self):
        self.write({"clients": {"gemini-cli": {"sessions": True, "calls": "3", "tools": {"person": "x"}}}})
        mcp_activity.record("gemini-cli", None, "person")
        entry = mcp_activity.load()["gemini-cli"]
        self.assertEqual((entry["sessions"], entry["calls"], entry["tools"]), (0, 1, {"person": 1}))

    def test_at_most_fifty_clients_are_kept_dropping_the_oldest(self):
        clients = {
            f"client-{n}": {"name": f"client-{n}", "last_seen": f"2026-01-01T00:00:{n:02d}+00:00", "sessions": 1}
            for n in range(mcp_activity.MAX_CLIENTS)
        }
        self.write({"clients": clients})
        mcp_activity.record("newcomer", "1.0")
        kept = mcp_activity.load()
        self.assertEqual(len(kept), mcp_activity.MAX_CLIENTS)
        self.assertIn("newcomer", kept)
        self.assertNotIn("client-0", kept)
        self.assertIn("client-1", kept)


if __name__ == "__main__":
    unittest.main()
