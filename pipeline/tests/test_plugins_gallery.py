import os
import tempfile
import unittest
from unittest import mock

import fake_keyring
import support
from test_plugins_cli import CliCase
from test_plugins_manifest import write_plugin

from tacito import keychain
from tacito.plugins import display, gallery, manifest, state

BUNDLED = {"apple-notes", "linear", "sharepoint", "brief-to-file", "issue-keys"}
PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 16


class GalleryCase(CliCase):
    def setUp(self):
        super().setUp()
        fake_keyring.install(self)
        every_system = mock.patch.object(gallery, "MACOS_ONLY", frozenset())
        every_system.start()
        self.addCleanup(every_system.stop)


class Catalog(GalleryCase):
    def test_bundled_plugins_with_their_display_metadata(self):
        code, out, _ = self.cli("catalog", "--json")
        self.assertEqual(code, 0)
        self.assertEqual(out["dir"], gallery.bundled_dir())
        self.assertEqual(out["invalid"], [])
        items = {p["name"]: p for p in out["plugins"]}
        self.assertEqual(set(items), BUNDLED)
        notes = items["apple-notes"]
        self.assertEqual(
            (notes["display_name"], notes["symbol"], notes["tint"], notes["category"], notes["author"]),
            ("Apple Notes", "note.text", "#F5B700", "notes", "Tácito"),
        )
        self.assertEqual(notes["events"], ["meeting.processed"])
        self.assertEqual(items["linear"]["events"], ["task.send"])
        self.assertFalse(notes["installed"])
        for item in items.values():
            with self.subTest(plugin=item["name"]):
                self.assertTrue(item["summary"])
                self.assertTrue(item["readme"].startswith("# "))
                self.assertIsNone(item["icon"])

    def test_nested_folders_and_invalid_manifests(self):
        with tempfile.TemporaryDirectory() as tmp:
            write_plugin(tmp, "top", {"api": 1, "displayName": "Top", "summary": "First"})
            write_plugin(os.path.join(tmp, "examples"), "nested")
            write_plugin(tmp, "broken", {"api": 1, "tint": "red"})
            os.makedirs(os.path.join(tmp, "empty"))
            with mock.patch.object(gallery, "bundled_dir", return_value=tmp):
                out = gallery.catalog()
        names = [p["name"] for p in out["plugins"]]
        self.assertEqual(names, ["nested", "top"])
        nested = out["plugins"][0]
        self.assertEqual((nested["display_name"], nested["summary"], nested["readme"]), ("nested", "demo", None))
        self.assertEqual(
            out["invalid"], [{"dir": os.path.join(tmp, "broken"), "error": "tint must be a color as #RRGGBB"}]
        )

    def test_a_missing_bundled_folder_is_an_empty_catalog(self):
        with mock.patch.object(gallery, "bundled_dir", return_value=os.path.join(self.base, "none")):
            self.assertEqual(gallery.catalog()["plugins"], [])


class Installing(GalleryCase):
    def test_install_copies_the_folder_unapproved(self):
        code, out, _ = self.cli("install", "issue-keys")
        self.assertEqual((code, out), (0, {"ok": True, "name": "issue-keys", "status": "disabled"}))
        target = os.path.join(self.dir, "issue-keys")
        self.assertTrue(os.path.isfile(os.path.join(target, "plugin.json")))
        self.assertFalse(os.path.exists(os.path.join(target, "__pycache__")))
        self.assertEqual([e for e in os.listdir(self.dir) if e.startswith(".")], [])
        items = {p["name"]: p for p in self.cli("catalog")[1]["plugins"]}
        self.assertTrue(items["issue-keys"]["installed"])

    def test_install_never_carries_an_old_approval(self):
        bundled = manifest.load_plugin(os.path.join(gallery.bundled_dir(), "linear"))
        os.makedirs(self.dir)
        state.enable(bundled, bundled.manifest_hash)
        self.assertEqual(self.cli("install", "linear")[1]["status"], "disabled")

    def test_install_refuses_an_installed_or_unknown_plugin(self):
        self.cli("install", "linear")
        code, out, _ = self.cli("install", "linear")
        self.assertEqual((code, out["error"]), (1, "linear is already installed"))
        code, out, _ = self.cli("install", "nope")
        self.assertEqual((code, out["error"]), (1, "nope is not a bundled plugin"))
        self.assertEqual(self.cli("install")[0], 2)


class Uninstalling(GalleryCase):
    def test_uninstall_removes_the_folder_disables_it_and_keeps_its_data(self):
        self.cli("install", "apple-notes")
        p = manifest.load_plugin(os.path.join(self.dir, "apple-notes"))
        state.enable(p, p.manifest_hash)
        data = os.path.join(self.data, "apple-notes")
        os.makedirs(data)
        code, out, _ = self.cli("uninstall", "apple-notes")
        self.assertEqual((code, out), (0, {"ok": True, "name": "apple-notes", "status": "disabled"}))
        self.assertFalse(os.path.exists(os.path.join(self.dir, "apple-notes")))
        self.assertTrue(os.path.isdir(data))
        self.assertEqual(state.status(p), state.Status.DISABLED)

    def test_uninstall_deletes_the_keys_of_the_plugin_and_no_others(self):
        keyring = fake_keyring.install(self)
        self.cli("install", "linear")
        self.cli("config", "linear", "LINEAR_API_KEY", stdin="fake-value\n")
        token = {"type": "string", "title": "Token", "sensitive": True}
        write_plugin(self.dir, "tracker", {"api": 1, "userConfig": {"TOKEN": token}})
        self.assertEqual(self.cli("config", "tracker", "TOKEN", stdin="other-value\n")[0], 0)
        self.assertEqual(self.cli("uninstall", "linear")[0], 0)
        self.assertEqual(list(keyring.values().values()), ["other-value"])

    def test_uninstall_deletes_the_keys_an_edited_copy_declares(self):
        keyring = fake_keyring.install(self)
        extra = {"type": "string", "title": "Extra", "sensitive": True}
        write_plugin(self.dir, "linear", {"api": 1, "userConfig": {"EXTRA": extra}})
        self.assertEqual(self.cli("config", "linear", "EXTRA", stdin="fake-value\n")[0], 0)
        self.assertEqual(self.cli("uninstall", "linear")[0], 0)
        self.assertEqual(keyring.values(), {})

    def test_a_copy_that_cannot_be_read_is_still_uninstalled(self):
        write_plugin(self.dir, "linear", {"api": 1, "tint": "red"})
        self.assertEqual(self.cli("uninstall", "linear")[0], 0)
        self.assertFalse(os.path.exists(os.path.join(self.dir, "linear")))

    def test_a_key_that_cannot_be_deleted_leaves_the_plugin_there_and_off(self):
        self.cli("install", "linear")
        p = manifest.load_plugin(os.path.join(self.dir, "linear"))
        state.enable(p, p.manifest_hash)
        self.cli("config", "linear", "LINEAR_API_KEY", stdin="fake-value\n")
        with mock.patch.object(keychain, "delete", side_effect=keychain.KeychainError("it is locked")):
            code, out, _ = self.cli("uninstall", "linear")
        self.assertEqual(code, 1)
        self.assertIn("could not delete LINEAR_API_KEY", out["error"])
        self.assertTrue(os.path.isdir(p.root))
        self.assertEqual(state.status(p), state.Status.DISABLED)

    def test_a_symlinked_plugin_loses_only_the_link(self):
        os.makedirs(self.dir)
        source = os.path.join(gallery.bundled_dir(), "linear")
        os.symlink(source, os.path.join(self.dir, "linear"))
        self.assertEqual(self.cli("uninstall", "linear")[0], 0)
        self.assertFalse(os.path.lexists(os.path.join(self.dir, "linear")))
        self.assertTrue(os.path.isfile(os.path.join(source, "plugin.json")))

    def test_custom_plugins_are_not_uninstalled(self):
        write_plugin(self.dir, "tracker", {"api": 1})
        code, out, _ = self.cli("uninstall", "tracker")
        self.assertEqual(code, 1)
        self.assertIn("custom plugins are removed by deleting their folder", out["error"])
        self.assertTrue(os.path.isdir(os.path.join(self.dir, "tracker")))


class Listing(GalleryCase):
    def test_list_marks_bundled_and_custom_plugins(self):
        self.cli("install", "linear")
        write_plugin(self.dir, "tracker", {"api": 1, "displayName": "Tracker", "symbol": "tray", "tint": "#112233"})
        plugins = {p["name"]: p for p in self.cli("list", "--json")[1]["plugins"]}
        self.assertEqual(
            (plugins["linear"]["source"], plugins["linear"]["display_name"], plugins["linear"]["dir"]),
            ("bundled", "Linear", os.path.join(self.dir, "linear")),
        )
        tracker = plugins["tracker"]
        self.assertEqual(
            (tracker["source"], tracker["display_name"], tracker["summary"], tracker["tint"], tracker["readme"]),
            ("custom", "Tracker", "demo", "#112233", None),
        )
        self.assertEqual([plugins[name]["modified"] for name in ("linear", "tracker")], [False, False])

    def origin(self, name):
        plugin = next(p for p in self.cli("list", "--json")[1]["plugins"] if p["name"] == name)
        return plugin["source"], plugin["modified"]

    def test_a_plugin_that_only_takes_the_name_of_a_bundled_one_is_not_bundled(self):
        write_plugin(self.dir, "linear", {"api": 1, "author": "Tácito"})
        self.assertEqual(self.origin("linear"), ("custom", True))

    def test_an_edited_copy_of_a_bundled_plugin_is_not_bundled(self):
        self.cli("install", "issue-keys")
        self.assertEqual(self.origin("issue-keys"), ("bundled", False))
        with open(os.path.join(self.dir, "issue-keys", "server.py"), "a", encoding="utf-8") as f:
            f.write("changed = True\n")
        self.assertEqual(self.origin("issue-keys"), ("custom", True))

    def test_a_link_to_the_bundled_folder_is_bundled(self):
        os.makedirs(self.dir)
        os.symlink(os.path.join(gallery.bundled_dir(), "linear"), os.path.join(self.dir, "linear"))
        self.assertEqual(self.origin("linear"), ("bundled", False))


class DisplayFields(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = os.path.realpath(tmp.name)

    def load(self, ext, files=None):
        root = write_plugin(self.base, "demo", {"api": 1, **ext})
        for name, content in (files or {}).items():
            path = os.path.join(root, name)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as f:
                f.write(content)
        return manifest.load_plugin(root)

    def test_every_field(self):
        p = self.load(
            {
                "displayName": "Demo",
                "summary": "Does one thing",
                "category": "tasks",
                "author": "Acme",
                "homepage": "https://acme.example/demo",
                "icon": "assets/icon.png",
                "symbol": "checklist",
                "tint": "#5E6AD2",
            },
            {"assets/icon.png": PNG, "README.md": b"# Demo\n"},
        )
        fields = display.fields(p)
        self.assertEqual(fields["icon"], os.path.join(os.path.realpath(p.root), "assets", "icon.png"))
        self.assertEqual(
            (fields["display_name"], fields["homepage"], fields["readme"]),
            ("Demo", "https://acme.example/demo", "# Demo\n"),
        )

    def test_a_long_readme_is_cut(self):
        p = self.load({}, {"README.md": b"x" * (display.MAX_README_CHARS + 10)})
        self.assertEqual(len(display.fields(p)["readme"]), display.MAX_README_CHARS)

    def test_invalid_fields(self):
        outside = os.path.join(self.base, "outside.png")
        with open(outside, "wb") as f:
            f.write(PNG)
        cases = [
            ({"displayName": "x" * 41}, {}),
            ({"summary": ""}, {}),
            ({"category": 3}, {}),
            ({"author": "two\nlines"}, {}),
            ({"homepage": "http://acme.example"}, {}),
            ({"homepage": "https://"}, {}),
            ({"symbol": "Bad Symbol"}, {}),
            ({"tint": "#12345"}, {}),
            ({"icon": "/etc/icon.png"}, {}),
            ({"icon": "../outside.png"}, {}),
            ({"icon": "icon.jpg"}, {"icon.jpg": PNG}),
            ({"icon": "missing.png"}, {}),
            ({"icon": "big.png"}, {"big.png": b"\0" * (display.MAX_ICON_BYTES + 1)}),
            ({"icon": 5}, {}),
        ]
        for ext, files in cases:
            with self.subTest(ext=ext), self.assertRaises(manifest.PluginError):
                self.load(ext, files)

    def test_an_icon_linked_outside_the_folder_is_rejected(self):
        outside = os.path.join(self.base, "outside.png")
        with open(outside, "wb") as f:
            f.write(PNG)
        root = write_plugin(self.base, "demo", {"api": 1, "icon": "icon.png"})
        os.symlink(outside, os.path.join(root, "icon.png"))
        with self.assertRaises(manifest.PluginError):
            manifest.load_plugin(root)

    @mock.patch.object(gallery, "MACOS_ONLY", frozenset())
    def test_bundled_manifests_parse(self):
        for path in gallery.bundled_folders():
            with self.subTest(path=path):
                self.assertEqual(manifest.load_plugin(path).display.author, "Tácito")
        self.assertEqual({os.path.basename(path) for path in gallery.bundled_folders()}, BUNDLED)


if __name__ == "__main__":
    unittest.main()
