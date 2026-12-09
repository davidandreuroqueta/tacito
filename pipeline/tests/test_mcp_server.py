import contextlib
import hashlib
import io
import json
import unittest
from unittest import mock

from test_brief import TemporaryIndex

from tacito import mcp_protocol, mcp_server


class ServerTests(TemporaryIndex):
    def setUp(self):
        super().setUp()
        self.sources = mcp_server.Sources(self.index_path, self.root)

    def converse(self, *messages):
        lines = [m if isinstance(m, bytes) else json.dumps(m).encode() for m in messages]
        output = io.StringIO()
        mcp_server.serve(self.sources, io.BytesIO(b"\n".join(lines) + b"\n"), output)
        return [json.loads(x) for x in output.getvalue().splitlines()]

    def call_tool(self, name, arguments):
        r = self.converse(
            {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": name, "arguments": arguments}}
        )[0]["result"]
        return r["isError"], json.loads(r["content"][0]["text"])

    def test_greeting_list_and_notification_without_reply(self):
        r = self.converse(
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}},
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
        )
        self.assertEqual([x["id"] for x in r], [1, 2])
        self.assertEqual(r[0]["result"]["protocolVersion"], "2025-03-26")
        self.assertEqual(
            [t["name"] for t in r[1]["result"]["tools"]], ["search_meetings", "transcript", "open_tasks", "person"]
        )

    def test_mcp_tools_are_english(self):
        r = self.converse({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
        tools = {t["name"]: t for t in r[0]["result"]["tools"]}
        self.assertEqual(list(tools), ["search_meetings", "transcript", "open_tasks", "person"])
        self.assertEqual(list(tools["search_meetings"]["inputSchema"]["properties"]), ["query", "limit"])
        self.assertEqual(list(tools["transcript"]["inputSchema"]["properties"]), ["folder"])
        self.assertEqual(list(tools["open_tasks"]["inputSchema"]["properties"]), ["person"])
        self.assertEqual(list(tools["person"]["inputSchema"]["properties"]), ["name"])

    def test_old_tool_names_are_unknown(self):
        r = self.converse(
            {
                "jsonrpc": "2.0",
                "id": 3,
                "method": "tools/call",
                "params": {"name": "buscar_reuniones", "arguments": {"consulta": "x"}},
            }
        )
        self.assertEqual(r[0]["error"]["code"], -32602)

    def test_protocol_errors(self):
        r = self.converse(
            b"no es json",
            {"jsonrpc": "2.0", "id": 7, "method": "otra/cosa"},
            {"jsonrpc": "2.0", "id": 8, "method": "tools/call", "params": {"name": "borrar"}},
            b"x" * (mcp_protocol.MAX_LINE + 10),
            {"jsonrpc": "2.0", "id": 9, "method": "ping"},
        )
        self.assertEqual([x.get("error", {}).get("code") for x in r], [-32700, -32601, -32602, -32700, None])
        self.assertEqual(r[-1], {"jsonrpc": "2.0", "id": 9, "result": {}})

    def test_malformed_tool_calls_get_an_error_and_the_server_keeps_answering(self):
        calls = [
            {"name": [], "arguments": {}},
            {"name": {"x": 1}, "arguments": {}},
            {"name": "search_meetings", "arguments": "x"},
            {"name": "search_meetings", "arguments": {"query": ["x"]}},
        ]
        messages = [{"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": c} for i, c in enumerate(calls)]
        replies = self.converse(*messages, {"jsonrpc": "2.0", "id": 99, "method": "ping"})
        self.assertEqual([r["id"] for r in replies], [0, 1, 2, 3, 99])
        self.assertEqual([r["error"]["code"] for r in replies[:3]], [-32602, -32602, -32602])
        self.assertTrue(replies[3]["result"]["isError"])
        self.assertEqual(replies[4]["result"], {})

    def test_deeply_nested_json_is_a_parse_error_not_a_crash(self):
        replies = self.converse(b"[" * 200_000 + b"]" * 200_000, {"jsonrpc": "2.0", "id": 1, "method": "ping"})
        self.assertEqual(replies[0]["error"]["code"], -32700)
        self.assertEqual(replies[1], {"jsonrpc": "2.0", "id": 1, "result": {}})

    def test_an_unexpected_failure_is_an_internal_error_not_a_crash(self):
        with (
            mock.patch.dict(mcp_server.ACTIONS, {"person": mock.Mock(side_effect=KeyError("boom"))}),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            replies = self.converse(
                {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "person", "arguments": {}}},
                {"jsonrpc": "2.0", "id": 2, "method": "ping"},
            )
        self.assertEqual((replies[0]["error"]["code"], replies[0]["error"]["message"]), (-32603, "internal error"))
        self.assertEqual(replies[1]["id"], 2)

    def test_search_meetings(self):
        error, data = self.call_tool("search_meetings", {"query": "Entra", "limit": 2})
        self.assertFalse(error)
        self.assertEqual(len(data["meetings"]), 2)
        self.assertIn("«Entra»", data["meetings"][0]["snippet"])

    def test_search_validates_the_limit(self):
        error, data = self.call_tool("search_meetings", {"query": "Entra", "limit": 500})
        self.assertTrue(error)
        self.assertIn("limit", data["error"])

    def test_transcript_only_for_indexed_folders(self):
        error, data = self.call_tool("transcript", {"folder": "2026-11-26_1000_Otra"})
        self.assertFalse(error)
        self.assertIn("# Comité de diseño", data["text"])
        for bad in ("../../etc", "/etc", self.tmp.name):
            self.assertTrue(self.call_tool("transcript", {"folder": bad})[0])

    def test_open_tasks_of_a_person(self):
        _, everything = self.call_tool("open_tasks", {})
        _, ana = self.call_tool("open_tasks", {"person": "Ana Pérez"})
        _, alice = self.call_tool("open_tasks", {"person": "Alice Martin"})
        self.assertIn("Mandar acta", [t["text"] for t in everything["tasks"]])
        self.assertEqual([t["text"] for t in alice["tasks"]], ["Mandar acta", "Revisar logs"])
        self.assertEqual(
            [t["text"] for t in ana["tasks"]],
            ["habrá que volver a mirarlo", "Revisar logs", "Quedó pendiente que Ana confirme los roles."],
        )

    def test_person(self):
        _, profile = self.call_tool("person", {"name": "ana.perez@client.example"})
        self.assertEqual(profile["total_meetings"], 3)
        self.assertEqual(profile["seen_as"], ["Ana Pérez", "ana.perez@client.example"])
        self.assertTrue(profile["first"].startswith("2026-11-20"))

    def test_does_not_write_to_the_index(self):
        with open(self.index_path, "rb") as f:
            before = hashlib.sha256(f.read()).hexdigest()
        for name, args in (
            ("search_meetings", {"query": "roles"}),
            ("person", {"name": "Luis"}),
            ("open_tasks", {}),
            ("transcript", {"folder": "2026-11-20_1000_QA"}),
        ):
            self.call_tool(name, args)
        with open(self.index_path, "rb") as f:
            self.assertEqual(hashlib.sha256(f.read()).hexdigest(), before)


if __name__ == "__main__":
    unittest.main()
