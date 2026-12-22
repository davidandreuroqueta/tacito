import importlib.util
import os
import sys
import tempfile
import unittest
from unittest import mock

import support
from test_plugins_manifest import write_plugin

from tacito.plugins import command_hook, gallery, manifest, runner

SERVER = """
import helper
from mcp.server import MCPServer

server = MCPServer("keys")


@server.tool()
def look() -> dict[str, str]:
    return {"ref": helper.REF}


server.run()
"""


class DigestCase(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = os.path.realpath(tmp.name)
        self.root = write_plugin(self.base, "demo", {"api": 1})

    def write(self, name, content=b"x"):
        path = os.path.join(self.root, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(content)
        return path

    def link(self, target, name):
        os.symlink(target, os.path.join(self.root, name))

    def digest(self):
        return manifest.load_plugin(self.root).manifest_hash


class WhatTheApprovalCovers(DigestCase):
    def test_compiled_code_and_tool_caches(self):
        seen = {self.digest()}
        for name in ("__pycache__/hook.cpython-314.pyc", "hook.pyc", ".mypy_cache/x.json", ".ruff_cache/x"):
            with self.subTest(name=name):
                self.write(name)
                self.assertNotIn(self.digest(), seen)
                seen.add(self.digest())
        before = self.digest()
        self.write("__pycache__/hook.cpython-314.pyc", b"other code")
        self.assertNotEqual(self.digest(), before)

    def test_only_the_file_that_the_finder_writes_is_left_out(self):
        before = self.digest()
        self.write(".DS_Store")
        self.write("assets/keep")
        with_folder = self.digest()
        self.write("assets/.DS_Store")
        self.assertEqual(self.digest(), with_folder)
        self.assertNotEqual(with_folder, before)

    def test_a_folder_named_like_the_file_of_the_finder_counts(self):
        before = self.digest()
        self.write(".DS_Store/hook.py")
        self.assertNotEqual(self.digest(), before)

    def test_links_that_stay_in_the_folder(self):
        self.write("bin/run.sh")
        before = self.digest()
        self.link("bin/run.sh", "run")
        self.link("bin", "tools")
        self.link("missing", "dangling")
        self.assertNotEqual(self.digest(), before)

    def test_links_that_leave_the_folder_are_rejected(self):
        os.makedirs(os.path.join(self.base, "demo-shared"))
        for target in ("/bin/sh", "../outside.py", "../demo-shared", self.base):
            with self.subTest(target=target):
                self.link(target, "run")
                with self.assertRaisesRegex(manifest.PluginError, "run is a link that leaves the plugin folder"):
                    self.digest()
                os.unlink(os.path.join(self.root, "run"))

    def test_the_plugin_folder_itself_can_be_a_link(self):
        self.write("hook.py")
        self.link("hook.py", "run")
        other = os.path.join(self.base, "installed")
        os.makedirs(other)
        os.symlink(self.root, os.path.join(other, "demo"))
        self.assertEqual(manifest.load_plugin(os.path.join(other, "demo")).manifest_hash, self.digest())

    def test_caches_of_the_bundled_folder_do_not_make_a_clean_copy_differ(self):
        clean = manifest.load_plugin(self.root)
        with mock.patch.object(gallery, "bundled_dir", return_value=self.base):
            copy = os.path.join(self.base, "copy")
            os.makedirs(copy)
            installed = manifest.load_plugin(write_plugin(copy, "demo", {"api": 1}))
            self.assertEqual(installed.manifest_hash, clean.manifest_hash)
            self.write("__pycache__/server.pyc")
            self.assertEqual(gallery.origin(installed), {"source": "bundled", "modified": False})


class RunningAPluginDoesNotChangeIt(DigestCase):
    def setUp(self):
        super().setUp()
        self.write("helper.py", b'REF = "ACME-1"\n')

    def test_a_command_hook(self):
        self.write("hook.py", b'import helper\n\nprint(\'{"ok": true, "ref": "\' + helper.REF + \'"}\')\n')
        plugin = manifest.load_plugin(self.root)
        command = (sys.executable, "${PLUGIN_ROOT}/hook.py")
        hook = manifest.Hook("brief.daily", 0, "command", None, None, None, {}, None, None, command)
        envelope = {"v": 1, "state_dir": os.path.join(self.base, "state", "")}
        out = command_hook.run_command(hook, plugin, envelope, secrets={}, timeout=20)
        self.assertEqual(out["ref"], "ACME-1")
        self.assertEqual(self.digest(), plugin.manifest_hash)

    @unittest.skipUnless(importlib.util.find_spec("mcp"), "the MCP SDK is not installed")
    def test_a_stdio_server(self):
        self.write("server.py", SERVER.encode())
        servers = {"keys": {"command": sys.executable, "args": ["${PLUGIN_ROOT}/server.py"]}}
        plugin = manifest.load_plugin(write_plugin(self.base, "demo", {"api": 1}, servers=servers))
        options = runner.ToolOptions(config={}, secrets={}, state_dir=os.path.join(self.base, "state"), timeout=20)
        [found] = runner.call_tools(plugin, plugin.servers["keys"], [("look", {})], options=options)
        self.assertEqual(found, {"ref": "ACME-1"})
        self.assertEqual(self.digest(), plugin.manifest_hash)


if __name__ == "__main__":
    unittest.main()
