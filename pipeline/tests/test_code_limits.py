import pathlib
import unittest

import support

PACKAGE = pathlib.Path(__file__).resolve().parents[1] / "tacito"
MAX_LINES = 200


class FileSizeTests(support.IsolatedCase):
    def test_every_module_stays_within_two_hundred_lines(self):
        long = {
            str(path.relative_to(PACKAGE)): count
            for path in PACKAGE.rglob("*.py")
            if (count := len(path.read_text(encoding="utf-8").splitlines())) > MAX_LINES
        }
        self.assertEqual(long, {})


if __name__ == "__main__":
    unittest.main()
