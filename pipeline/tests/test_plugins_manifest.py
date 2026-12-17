import json
import os
import tempfile
import unittest
from unittest import mock

import support

from tacito.plugins import manifest as plugin_manifest

LINEAR = {
    "api": 1,
    "scopes": ["meeting.meta", "tasks"],
    "userConfig": {"LINEAR_API_KEY": {"type": "string", "sensitive": True, "title": "Linear API key"}},
    "headers": {"linear": {"Authorization": "Bearer {{config.LINEAR_API_KEY}}"}},
    "hooks": {
        "task.send": [
            {
                "type": "mcp_tool",
                "label": "Linear",
                "server": "linear",
                "tool": "save_issue",
                "input": {"title": "{{task.text}}"},
                "result": {"ref": "{{identifier}}", "url": "{{url}}"},
            }
        ]
    },
}
HTTP = {"linear": {"type": "streamable-http", "url": "https://mcp.linear.app/mcp"}}
STDIO = {"srv": {"command": "python3", "args": ["s.py"], "env": {"A": "1"}}}


def write_plugin(base, name, extension=None, *, servers=None, manifest_extra=None):
    root = os.path.join(base, name)
    os.makedirs(root, exist_ok=True)
    manifest = {"name": name, "version": "0.1.0", "description": "demo"}
    if extension is not None:
        manifest["extensions"] = {plugin_manifest.NAMESPACE: extension}
    manifest.update(manifest_extra or {})
    with open(os.path.join(root, "plugin.json"), "w") as f:
        json.dump(manifest, f)
    if servers is not None:
        with open(os.path.join(root, "mcp.json"), "w") as f:
            json.dump({"mcpServers": servers}, f)
    return root


def hook(event="meeting.processed", **kw):
    h = {"type": "mcp_tool", "server": "srv", "tool": "t"}
    h.update(kw)
    return {"api": 1, "scopes": [], "hooks": {event: [h]}}


class ManifestCase(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = self.tmp.name

    def rejects(self, text, name="demo", **kw):
        root = write_plugin(self.base, name, **kw)
        with self.assertRaises(plugin_manifest.PluginError) as cm:
            plugin_manifest.load_plugin(root)
        self.assertIn(text, str(cm.exception))

    def test_loads_spec_example(self):
        p = plugin_manifest.load_plugin(write_plugin(self.base, "linear", LINEAR, servers=HTTP))
        self.assertEqual(p.scopes, ("meeting.meta", "tasks"))
        h = p.hooks_for("task.send")[0]
        self.assertEqual((h.label, h.kind, h.server, h.tool), ("Linear", "mcp_tool", "linear", "save_issue"))
        self.assertEqual(p.servers["linear"].kind, "http")
        self.assertEqual(p.servers["linear"].headers["Authorization"], "Bearer {{config.LINEAR_API_KEY}}")
        self.assertTrue(p.user_config[0].sensitive)
        self.assertEqual(p.hooks_for("brief.daily"), [])

    def test_plugin_without_extension_is_valid_without_hooks(self):
        p = plugin_manifest.load_plugin(write_plugin(self.base, "bare"))
        self.assertEqual((p.hooks, p.scopes, p.servers), ((), (), {}))

    def test_rejects_name_different_from_folder(self):
        root = write_plugin(self.base, "demo")
        os.rename(root, os.path.join(self.base, "other"))
        with self.assertRaises(plugin_manifest.PluginError):
            plugin_manifest.load_plugin(os.path.join(self.base, "other"))

    def test_rejects_bad_names(self):
        for n in ("Demo", "a--b", "a..b", "-a", "a-", "config"):
            with self.subTest(n):
                self.rejects("name", name=n)

    def test_rejects_api_2(self):
        self.rejects("unsupported api", extension={"api": 2})

    def test_rejects_unknown_event(self):
        self.rejects("x.y", extension={"api": 1, "hooks": {"x.y": []}})

    def test_rejects_unknown_scope(self):
        self.rejects("everything", extension={"api": 1, "scopes": ["everything"]})

    def test_rejects_unknown_hook_type(self):
        self.rejects("magic", extension={"api": 1, "hooks": {"brief.daily": [{"type": "magic"}]}})

    def test_rejects_match_outside_live_segments(self):
        self.rejects("match", extension=hook("task.send", match="x", label="L"), servers=STDIO)

    def test_match_allowed_in_live_segments_and_validated(self):
        def ext(match):
            return hook("live.segments", match=match) | {"scopes": ["segments"]}

        p = plugin_manifest.load_plugin(write_plugin(self.base, "demo", ext("[A-Z]+-\\d+"), servers=STDIO))
        self.assertEqual(p.hooks_for("live.segments")[0].match, "[A-Z]+-\\d+")
        self.rejects("invalid match", name="d2", extension=ext("("), servers=STDIO)
        self.rejects("invalid match", name="d3", extension=ext("x" * 501), servers=STDIO)

    def test_rejects_match_without_segments_scope(self):
        ext = hook("live.segments", match="[A-Z]+-\\d+") | {"scopes": ["meeting.meta"]}
        self.rejects("match hooks need the segments scope", extension=ext, servers=STDIO)

    def test_rejects_match_on_command_hook(self):
        ext = {"api": 1, "hooks": {"live.segments": [{"type": "command", "command": ["x"], "match": "a"}]}}
        self.rejects("match", extension=ext)

    def test_rejects_task_send_without_label(self):
        self.rejects("label", extension=hook("task.send"), servers=STDIO)

    def test_rejects_unknown_server(self):
        self.rejects("nope", extension=hook(server="nope"), servers=STDIO)

    def test_rejects_empty_tool(self):
        self.rejects("tool", extension=hook(tool=""), servers=STDIO)

    def test_command_hook_requires_argv(self):
        for cmd in ("echo hi", [], [""], [1]):
            with self.subTest(cmd):
                ext = {"api": 1, "hooks": {"brief.daily": [{"type": "command", "command": cmd}]}}
                self.rejects("command", name="demo", extension=ext)
                os.remove(os.path.join(self.base, "demo", "plugin.json"))
        ext = {"api": 1, "hooks": {"brief.daily": [{"type": "command", "command": ["./run.sh", "x"]}]}}
        p = plugin_manifest.load_plugin(write_plugin(self.base, "ok", ext))
        self.assertEqual(p.hooks[0].command, ("./run.sh", "x"))

    def test_rejects_sse(self):
        self.rejects(
            "sse servers are not supported",
            extension={"api": 1},
            servers={"s": {"type": "sse", "url": "https://x.example/sse"}},
        )

    def test_rejects_plain_http_non_loopback(self):
        self.rejects("url", extension={"api": 1}, servers={"s": {"type": "http", "url": "http://example.com/mcp"}})

    def test_accepts_loopback_http_and_infers_stdio(self):
        p = plugin_manifest.load_plugin(
            write_plugin(
                self.base,
                "demo",
                {"api": 1},
                servers={"a": {"type": "http", "url": "http://127.0.0.1:8000/mcp"}, **STDIO},
            )
        )
        self.assertEqual(p.servers["a"].kind, "http")
        self.assertEqual(
            (p.servers["srv"].kind, p.servers["srv"].args, p.servers["srv"].env), ("stdio", ("s.py",), {"A": "1"})
        )

    def test_rejects_extra_user_config_key(self):
        uc = {"K": {"type": "string", "title": "t", "description": "d", "extra": 1}}
        self.rejects("extra", extension={"api": 1, "userConfig": uc})

    def test_rejects_bad_user_config_type(self):
        self.rejects("type", extension={"api": 1, "userConfig": {"K": {"type": "list", "title": "t"}}})

    def test_rejects_a_default_that_does_not_fit_the_type(self):
        for field in (
            {"type": "number", "default": "5"},
            {"type": "number", "default": True},
            {"type": "boolean", "default": "true"},
        ):
            with self.subTest(field=field):
                self.rejects("default must be", extension={"api": 1, "userConfig": {"K": {**field, "title": "t"}}})

    def test_reads_dot_mcp_json_fallback(self):
        root = write_plugin(self.base, "demo", {"api": 1}, servers=STDIO)
        os.rename(os.path.join(root, "mcp.json"), os.path.join(root, ".mcp.json"))
        p = plugin_manifest.load_plugin(root)
        self.assertIn("srv", p.servers)

    def test_hash_changes_with_mcp_file(self):
        root = write_plugin(self.base, "demo", {"api": 1}, servers=STDIO)
        h1 = plugin_manifest.load_plugin(root).manifest_hash
        write_plugin(self.base, "demo", {"api": 1}, servers={"srv": {"command": "other"}})
        h2 = plugin_manifest.load_plugin(root).manifest_hash
        self.assertNotEqual(h1, h2)
        self.assertEqual(len(h1), 64)

    def test_hash_covers_every_file_the_hooks_run_but_not_caches(self):
        root = write_plugin(self.base, "demo", {"api": 1}, servers=STDIO)
        os.makedirs(os.path.join(root, "bin", "__pycache__"))
        with open(os.path.join(root, "bin", "hook.py"), "w") as f:
            f.write("print(1)\n")
        first = plugin_manifest.load_plugin(root).manifest_hash
        with open(os.path.join(root, "bin", "__pycache__", "hook.cpython-311.pyc"), "wb") as f:
            f.write(b"cache")
        with open(os.path.join(root, ".DS_Store"), "wb") as f:
            f.write(b"finder")
        self.assertEqual(plugin_manifest.load_plugin(root).manifest_hash, first)
        with open(os.path.join(root, "bin", "hook.py"), "w") as f:
            f.write("print(2)\n")
        edited = plugin_manifest.load_plugin(root).manifest_hash
        self.assertNotEqual(edited, first)
        os.chmod(os.path.join(root, "bin", "hook.py"), 0o755)
        executable = plugin_manifest.load_plugin(root).manifest_hash
        self.assertEqual(executable == edited, support.WINDOWS)
        os.symlink("/bin/sh", os.path.join(root, "bin", "run"))
        self.assertNotEqual(plugin_manifest.load_plugin(root).manifest_hash, executable)

    @unittest.skipIf(support.IGNORES_PERMISSIONS, "this user reads files without permission")
    def test_an_unreadable_file_is_a_plugin_error(self):
        root = write_plugin(self.base, "demo", {"api": 1})
        os.symlink("missing", os.path.join(root, "dangling"))
        os.makedirs(os.path.join(root, "locked"))
        with open(os.path.join(root, "locked", "x"), "w") as f:
            f.write("x")
        os.chmod(os.path.join(root, "locked", "x"), 0)
        self.addCleanup(os.chmod, os.path.join(root, "locked", "x"), 0o600)
        with self.assertRaisesRegex(plugin_manifest.PluginError, "cannot read plugin"):
            plugin_manifest.load_plugin(root)

    def test_rejects_oversized_manifest(self):
        root = write_plugin(self.base, "demo", manifest_extra={"description": "x" * 300_000})
        with self.assertRaises(plugin_manifest.PluginError):
            plugin_manifest.load_plugin(root)

    def test_rejects_non_object_manifest(self):
        root = write_plugin(self.base, "demo")
        with open(os.path.join(root, "plugin.json"), "w") as f:
            f.write("[]")
        with self.assertRaises(plugin_manifest.PluginError):
            plugin_manifest.load_plugin(root)

    def test_discover_reports_invalid_without_failing(self):
        write_plugin(self.base, "good", {"api": 1})
        os.makedirs(os.path.join(self.base, "rota"))
        with open(os.path.join(self.base, "rota", "plugin.json"), "w") as f:
            f.write("{no json")
        plugins, errors = plugin_manifest.discover(self.base)
        self.assertEqual(list(plugins and [p.name for p in plugins]), ["good"])
        self.assertEqual(list(errors), ["rota"])
        self.assertEqual(plugin_manifest.discover(os.path.join(self.base, "missing")), ([], {}))

    def raw_manifest(self, name, text):
        root = os.path.join(self.base, name)
        os.makedirs(root)
        with open(os.path.join(root, "plugin.json"), "w") as f:
            f.write(text)
        return root

    def test_discover_survives_malformed_manifests(self):
        write_plugin(self.base, "good", {"api": 1})
        bad = {
            "hooks-list": {"api": 1, "hooks": []},
            "uc-list": {"api": 1, "userConfig": []},
            "server-list": hook(server=[]),
            "ext-list": [],
            "scopes-str": {"api": 1, "scopes": "tasks"},
            "event-items-dict": {"api": 1, "hooks": {"brief.daily": {}}},
        }
        for name, ext in bad.items():
            write_plugin(self.base, name, ext, servers=STDIO)
        write_plugin(self.base, "bad-url", {"api": 1}, servers={"s": {"type": "http", "url": "http://[::1"}})
        self.raw_manifest("deep", '{"name": "deep", "x": ' + "[" * 262_000)
        plugins, errors = plugin_manifest.discover(self.base)
        self.assertEqual([p.name for p in plugins], ["good"])
        self.assertEqual(set(errors), set(bad) | {"bad-url", "deep"})

    @unittest.skipIf(support.WINDOWS, "Windows has no named pipes in folders")
    def test_rejects_fifo_without_hanging(self):
        root = os.path.join(self.base, "fifo")
        os.makedirs(root)
        os.mkfifo(os.path.join(root, "plugin.json"))
        with self.assertRaisesRegex(plugin_manifest.PluginError, "regular file"):
            plugin_manifest.load_plugin(root)

    def test_oversize_read_is_bounded(self):
        root = self.raw_manifest(
            "big", '{"name": "big", "description": "' + "x" * plugin_manifest.MAX_MANIFEST_BYTES + '"}'
        )
        with self.assertRaisesRegex(plugin_manifest.PluginError, "256 KB"):
            plugin_manifest.load_plugin(root)

    def test_rejects_bad_user_config_keys(self):
        for key in ("lower", "1A", "A-B", "A" * 65):
            with self.subTest(key):
                self.rejects(
                    "userConfig",
                    name="demo",
                    extension={"api": 1, "userConfig": {key: {"type": "string", "title": "t"}}},
                )

    def test_rejects_non_boolean_flags(self):
        for flag in ("sensitive", "required"):
            for value in ("false", 1, None):
                with self.subTest(flag=flag, value=value):
                    self.rejects(
                        "booleans",
                        name="demo",
                        extension={"api": 1, "userConfig": {"K": {"type": "string", "title": "t", flag: value}}},
                    )

    def test_inline_plugin_named_config(self):
        self.assertIsNone(plugin_manifest.inline_plugin(None))
        cfg = {
            "scopes": ["tasks"],
            "mcpServers": STDIO,
            "hooks": {"brief.daily": [{"type": "mcp_tool", "server": "srv", "tool": "t"}]},
        }
        with mock.patch.dict(os.environ, {"TACITO_CONFIG": os.path.join(self.base, "c", "config.json")}):
            p = plugin_manifest.inline_plugin(cfg)
        self.assertEqual((p.name, p.root, p.scopes), ("config", os.path.join(self.base, "c"), ("tasks",)))
        self.assertEqual(p.user_config, ())
        self.assertEqual(len(p.hooks_for("brief.daily")), 1)


if __name__ == "__main__":
    unittest.main()
