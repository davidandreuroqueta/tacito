import io
import os
import sys
import unittest
from unittest import mock

import support

from tacito import advice, engines, platforms
from tacito.platforms import System
from tacito.plugins import gallery, launch


def on(system: System):
    return mock.patch.object(platforms, "current", return_value=system)


class FolderTests(support.IsolatedCase):
    def test_macos_keeps_its_library_folders(self):
        with on(System.MACOS):
            self.assertEqual(platforms.config_dir(), "~/.config/tacito")
            self.assertEqual(platforms.data_dir(), "~/Library/Application Support/Tacito")
            self.assertEqual(platforms.cache_dir(), "~/Library/Caches/Tacito")
            self.assertEqual(platforms.other_apps_dir(), "~/Library/Application Support")

    def test_linux_follows_the_xdg_folders(self):
        with on(System.LINUX):
            self.assertEqual(platforms.config_dir(), "~/.config/tacito")
            self.assertEqual(platforms.data_dir(), "~/.local/share/tacito")
            self.assertEqual(platforms.cache_dir(), "~/.cache/tacito")
            self.assertEqual(platforms.other_apps_dir(), "~/.config")
            absolute = os.path.abspath("data")
            with mock.patch.dict(os.environ, {"XDG_DATA_HOME": absolute, "XDG_CACHE_HOME": "relative"}):
                self.assertEqual(platforms.data_dir(), f"{absolute}/tacito")
                self.assertEqual(platforms.cache_dir(), "~/.cache/tacito")

    def test_windows_uses_the_application_data_folders(self):
        roaming, local = os.path.abspath("Roaming"), os.path.abspath("Local")
        with on(System.WINDOWS), mock.patch.dict(os.environ, {"APPDATA": roaming, "LOCALAPPDATA": local}):
            self.assertEqual(platforms.config_dir(), os.path.join(roaming, "Tacito"))
            self.assertEqual(platforms.data_dir(), os.path.join(local, "Tacito"))
            self.assertEqual(platforms.cache_dir(), os.path.join(local, "Tacito", "Cache"))
            self.assertEqual(platforms.other_apps_dir(), roaming)
            self.assertIn(os.path.join(local, "Microsoft", "WinGet", "Links"), platforms.tool_dirs())
            self.assertIn(os.path.join(local, "Programs", "whisper.cpp", "Release"), platforms.tool_dirs())


class ToolTests(support.IsolatedCase):
    def test_homebrew_is_searched_only_on_macos(self):
        for system in System:
            with self.subTest(system), on(system):
                has_homebrew = any("homebrew" in folder for folder in platforms.tool_dirs())
                self.assertEqual(has_homebrew, system is System.MACOS)

    def test_a_missing_tool_keeps_its_name(self):
        self.assertIsNone(platforms.find_tool("tacito-no-such-tool"))
        self.assertEqual(platforms.tool("tacito-no-such-tool"), "tacito-no-such-tool")

    def test_every_tool_has_advice_on_every_system(self):
        for system in System:
            for name in advice.INSTALL:
                with self.subTest(system=system, tool=name), on(system):
                    self.assertTrue(advice.missing(name).startswith(f"{name} not found: "))
                    self.assertEqual("brew" in advice.missing(name), system is System.MACOS)


class EngineTests(support.IsolatedCase):
    def test_the_mlx_engines_are_only_offered_on_apple_silicon(self):
        for system, machine, offered in (
            (System.MACOS, "arm64", True),
            (System.MACOS, "x86_64", False),
            (System.LINUX, "aarch64", False),
            (System.WINDOWS, "ARM64", False),
        ):
            with (
                self.subTest(system=system, machine=machine),
                on(system),
                mock.patch.object(platforms.platform, "machine", return_value=machine),
            ):
                self.assertEqual(engines.Engine.MLX_WHISPER in engines.available(), offered)
                self.assertEqual(engines.Engine.PARAKEET in engines.available(), offered)
                self.assertIn(engines.Engine.WHISPER_CPP, engines.available())

    def test_an_mlx_engine_elsewhere_says_what_to_choose(self):
        for run in (engines.engine_mlx_whisper, engines.engine_parakeet):
            with on(System.LINUX), self.assertRaisesRegex(RuntimeError, "choose whisper_cpp in Settings"):
                run("in.wav", "/tmp")


class PluginTests(support.IsolatedCase):
    def test_apple_notes_is_only_offered_on_macos(self):
        for system in System:
            with self.subTest(system), on(system):
                self.assertEqual(
                    "apple-notes" in map(os.path.basename, gallery.bundled_folders()), system is System.MACOS
                )

    def test_windows_runs_python_hooks_with_this_interpreter(self):
        command = ["/usr/bin/env", "python3", "hook.py"]
        with on(System.WINDOWS):
            self.assertEqual(launch.native_command(command), [sys.executable, "hook.py"])
            self.assertEqual(launch.native_command(["/usr/bin/env", "node", "hook.js"]), ["node", "hook.js"])
        with on(System.LINUX):
            self.assertEqual(launch.native_command(command), command)

    def test_windows_hooks_keep_the_variables_programs_need_to_start(self):
        with on(System.WINDOWS), mock.patch.dict(os.environ, {"SYSTEMROOT": "C:\\Windows", "SECRET_X": "v"}):
            env = launch.process_env({}, "state")
        self.assertEqual(env["SYSTEMROOT"], "C:\\Windows")
        self.assertNotIn("SECRET_X", env)


class StreamTests(support.IsolatedCase):
    def test_output_is_utf8_with_plain_line_ends(self):
        raw = io.BytesIO()
        out = io.TextIOWrapper(raw, encoding="cp1252")
        with mock.patch.object(sys, "stdout", out), mock.patch.object(sys, "stdin", io.StringIO()):
            platforms.use_utf8_streams()
            print("Tácito ✓")
            out.flush()
        self.assertEqual(raw.getvalue(), "Tácito ✓\n".encode())


if __name__ == "__main__":
    unittest.main()
