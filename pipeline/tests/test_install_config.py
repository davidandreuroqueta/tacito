import contextlib
import io
import json
import os
import tempfile
import unittest

import support

from tacito import install_config


def run(*argv: str) -> tuple[int, str, str]:
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = install_config.main(list(argv))
    return code, out.getvalue(), err.getvalue()


class InstallConfigTests(support.IsolatedCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(dir=support.TMP_HOME)
        self.path = os.path.join(self.dir, "config.json")

    def test_unknown_arguments_print_the_usage(self):
        code, out, err = run("bogus")
        self.assertEqual((code, out), (2, ""))
        self.assertIn("usage:", err)

    def test_set_python_reports_whether_it_changed(self):
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump({"python": "/old"}, f)
        self.assertEqual(run("set-python", self.path, "/new")[:2], (0, "True\n"))
        self.assertEqual(run("set-python", self.path, "/new")[:2], (0, "False\n"))

    def test_set_python_on_a_broken_file_fails_with_the_reason(self):
        with open(self.path, "w", encoding="utf-8") as f:
            f.write("[]")
        code, out, err = run("set-python", self.path, "/new")
        self.assertEqual((code, out), (1, ""))
        self.assertIn("could not update", err)

    def test_migrate_without_a_legacy_config_fails(self):
        self.assertEqual(run("migrate")[0], 1)


if __name__ == "__main__":
    unittest.main()
