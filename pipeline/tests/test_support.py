import os
import pwd
import unittest

import support

from tacito import config


class ConfigRestoreTests(support.IsolatedCase):
    def test_a_config_set_for_one_test_is_gone_when_it_ends(self):
        seen = []

        class Inner(support.IsolatedCase):
            def runTest(inner):
                support.use_config(inner, {"me": "Zed"})
                seen.append(config.current()["me"])

        Inner().run(unittest.TestResult())
        self.assertEqual(seen, ["Zed"])
        self.assertEqual(config.current()["me"], config.DEFAULTS["me"])


class HomeIsolationTests(support.IsolatedCase):
    def test_tests_cannot_reach_the_real_home(self):
        real_home = pwd.getpwuid(os.getuid()).pw_dir
        self.assertNotEqual(os.path.expanduser("~"), real_home)
        home = os.path.expanduser("~")
        self.assertEqual(home, support.TMP_HOME)
        defaults = config.merged(config.DEFAULTS, {})
        for label, path in (
            ("meetings folder", config.meetings_dir()),
            ("config path", config.config_path()),
            ("config folder", os.path.expanduser(config.CONFIG_DIR)),
            ("legacy config folder", os.path.expanduser(config.LEGACY_CONFIG_DIR)),
            ("plugins dir", os.path.expanduser(defaults["plugins"]["dir"])),
            ("plugins state", os.path.expanduser(defaults["plugins"]["state"])),
            ("plugins data", os.path.expanduser(defaults["plugins"]["data"])),
            ("locks dir", os.path.expanduser(defaults["heavy"]["locks"])),
            ("voices library", os.path.expanduser(defaults["voices"]["library"])),
            ("index", config.index_path()),
        ):
            with self.subTest(path=label):
                self.assertTrue(
                    os.path.realpath(path).startswith(os.path.realpath(home) + os.sep),
                    f"{label} escapes the temporary home: {path}",
                )
