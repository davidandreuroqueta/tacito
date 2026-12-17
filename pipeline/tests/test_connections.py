import contextlib
import io
import json
import os
import shutil
import unittest
from unittest import mock

import support
from test_mcp_activity import clear_activity

from tacito import cli, cli_connections, mcp_activity, mcp_client_config, platforms

OTHER_APPS = os.path.relpath(os.path.expanduser(platforms.other_apps_dir()), os.path.expanduser("~"))
IDS = ["claude-code", "claude-desktop", "codex", "cursor", "vscode", "gemini", "devin", "opencode"]
TACITO_ENTRY = {"command": "/path/to/python", "args": ["-I", "-m", "tacito", "mcp"]}
OTHER_ENTRY = {"command": "npx", "args": ["other-server"]}


class FakeHomeCase(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        clear_activity(self)
        env = mock.patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
        self.home = os.path.expanduser("~")
        self.made: list[str] = []
        self.addCleanup(self.remove_made)

    def remove_made(self) -> None:
        for path in reversed(self.made):
            if os.path.isdir(path):
                shutil.rmtree(path, ignore_errors=True)
            elif os.path.exists(path):
                os.unlink(path)

    def put(self, relative: str, content) -> str:
        path = os.path.join(self.home, relative)
        top = os.path.join(self.home, relative.split(os.sep)[0])
        if top not in self.made:
            self.made.append(top)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(content if isinstance(content, str) else json.dumps(content))
        return path

    def result(self) -> dict:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(cli.main(["connections"]), 0)
        return json.loads(out.getvalue().strip().splitlines()[-1])

    def by_id(self) -> dict:
        return {c["id"]: c for c in self.result()["clients"]}


class ConfiguredTests(FakeHomeCase):
    def test_nothing_installed_gives_every_client_unconfigured_in_order(self):
        doc = self.result()
        self.assertEqual(doc["ok"], True)
        self.assertEqual([c["id"] for c in doc["clients"]], IDS)
        self.assertEqual(doc["unknown"], [])
        for c in doc["clients"]:
            self.assertEqual(c["configured"], None if c["id"] == "devin" else False)
            self.assertEqual((c["config_path"], c["connected"], c["sessions"], c["calls"]), (None, False, 0, 0))

    def test_each_tool_config_with_the_tacito_entry_is_found(self):
        support_dir = OTHER_APPS
        paths = {
            "claude-code": self.put(".claude.json", {"mcpServers": {"tacito": TACITO_ENTRY}}),
            "claude-desktop": self.put(
                os.path.join(support_dir, "Claude", "claude_desktop_config.json"), {"mcpServers": {"t": TACITO_ENTRY}}
            ),
            "codex": self.put(os.path.join(".codex", "config.toml"), '[mcp_servers.tacito]\ncommand = "python"\n'),
            "cursor": self.put(os.path.join(".cursor", "mcp.json"), {"mcpServers": {"tacito": {}}}),
            "vscode": self.put(os.path.join(support_dir, "Code", "User", "mcp.json"), {"servers": {"tacito": {}}}),
            "gemini": self.put(os.path.join(".gemini", "settings.json"), {"mcpServers": {"tacito": {}}}),
            "opencode": self.put(os.path.join(".config", "opencode", "opencode.json"), {"mcp": {"tacito": {}}}),
        }
        clients = self.by_id()
        for ident, path in paths.items():
            self.assertEqual((clients[ident]["configured"], clients[ident]["config_path"]), (True, path), ident)

    def test_entries_for_other_servers_or_invalid_files_are_not_configured(self):
        support_dir = OTHER_APPS
        self.put(".claude.json", {"mcpServers": {"other": OTHER_ENTRY, "odd": "x"}, "projects": {"/p": "x"}})
        self.put(os.path.join(support_dir, "Claude", "claude_desktop_config.json"), "{ not json")
        self.put(os.path.join(".codex", "config.toml"), "[mcp_servers\n")
        self.put(os.path.join(".cursor", "mcp.json"), [1, 2])
        self.put(os.path.join(support_dir, "Code", "User", "settings.json"), {"mcp": {"servers": []}})
        self.put(os.path.join(".gemini", "settings.json"), {"mcpServers": {"x": {"command": ["a", 1], "args": "b"}}})
        self.put(os.path.join(".config", "opencode", "opencode.json"), b"\xff".decode("latin-1"))
        self.assertEqual({c["configured"] for c in self.result()["clients"]}, {False, None})

    def test_claude_code_profiles_projects_and_custom_config_dir(self):
        self.put(".claude.json", {"projects": {"/x": {"mcpServers": {}}}})
        profile = self.put(
            os.path.join(".claude-work", ".claude.json"), {"projects": {"/y": {"mcpServers": {"s": TACITO_ENTRY}}}}
        )
        self.assertEqual(self.by_id()["claude-code"]["config_path"], profile)
        custom = self.put(os.path.join("custom", ".claude.json"), {"mcpServers": {"tacito": {}}})
        os.environ["CLAUDE_CONFIG_DIR"] = os.path.join(self.home, "custom")
        self.assertEqual(self.by_id()["claude-code"]["config_path"], custom)

    def test_vscode_settings_json_is_also_read(self):
        path = os.path.join(OTHER_APPS, "Code", "User", "settings.json")
        found = self.put(path, {"mcp.servers": {"t": TACITO_ENTRY}})
        self.assertEqual(self.by_id()["vscode"]["config_path"], found)

    def test_has_tacito_needs_a_dict(self):
        self.assertFalse(mcp_client_config.has_tacito(["tacito"]))


class ConnectedTests(FakeHomeCase):
    def test_real_client_names_map_to_their_tool(self):
        expected = {
            "claude-code": "claude-code",
            "claude-ai": "claude-desktop",
            "local-agent-mode-tacito": "claude-desktop",
            "Claude Desktop": "claude-desktop",
            "codex-mcp-client": "codex",
            "Cursor": "cursor",
            "cursor-vscode": "cursor",
            "cursor-vscode (via mcp-remote 0.1.29)": "cursor",
            "Visual Studio Code": "vscode",
            "Visual Studio Code - Insiders": "vscode",
            "Code - OSS": "vscode",
            "gemini-cli-mcp-client": "gemini",
            "Devin": "devin",
            "opencode": "opencode",
            "my-own-agent": None,
        }
        self.assertEqual({name: cli_connections.client_id(name) for name in expected}, expected)

    def test_activity_is_merged_per_tool_and_unknown_names_are_listed(self):
        with mock.patch.object(mcp_activity, "_now", return_value="2026-12-01T09:00:00+01:00"):
            mcp_activity.record("Visual Studio Code", "1.99")
            mcp_activity.record("my-own-agent", "0.1", "open_tasks")
        with mock.patch.object(mcp_activity, "_now", return_value="2026-12-02T09:00:00+01:00"):
            mcp_activity.record("Visual Studio Code - Insiders", "1.100")
            mcp_activity.record("Visual Studio Code - Insiders", "1.100", "search_meetings")
            mcp_activity.record("other-agent", None)
        doc = self.result()
        vscode = {c["id"]: c for c in doc["clients"]}["vscode"]
        self.assertEqual(
            vscode,
            {
                "id": "vscode",
                "configured": False,
                "config_path": None,
                "connected": True,
                "name": "Visual Studio Code - Insiders",
                "version": "1.100",
                "first_seen": "2026-12-01T09:00:00+01:00",
                "last_seen": "2026-12-02T09:00:00+01:00",
                "sessions": 2,
                "calls": 1,
            },
        )
        self.assertEqual([u["name"] for u in doc["unknown"]], ["other-agent", "my-own-agent"])
        self.assertEqual(set(doc["unknown"][1]), set(cli_connections.ACTIVITY_FIELDS))

    def test_entries_with_odd_fields_still_read(self):
        os.makedirs(os.path.dirname(mcp_activity.log_path()), exist_ok=True)
        with open(mcp_activity.log_path(), "w", encoding="utf-8") as f:
            json.dump({"clients": {"cursor": {"sessions": "x", "last_seen": 5}}}, f)
        cursor = self.by_id()["cursor"]
        self.assertEqual((cursor["connected"], cursor["name"], cursor["first_seen"]), (True, "cursor", None))


if __name__ == "__main__":
    unittest.main()
