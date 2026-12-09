import os
import shutil
import sys
import tempfile
import unittest
from unittest import mock

import support

from tacito import uvscript

FAKE_UV = f"""#!{sys.executable}
import subprocess, sys
args = sys.argv[1:]
script = args[args.index("-I") + 1:]
sys.exit(subprocess.run([sys.executable, "-I", *script]).returncode)
"""

WRITES_LIST = "import json, sys\njson.dump([{'n': sys.argv[3]}], open(sys.argv[2], 'w'))\n"
WRITES_OBJECT = "import json, sys\njson.dump({'n': sys.argv[3]}, open(sys.argv[2], 'w'))\n"
FAILS = "import sys\nsys.stderr.write('model missing')\nsys.exit(3)\n"
HANGS = "import os\nreader, writer = os.pipe()\nos.read(reader, 1)\n"


class UvScriptTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-uvscript-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        uv = os.path.join(self.tmp, "uv")
        with open(uv, "w", encoding="utf-8") as f:
            f.write(FAKE_UV)
        os.chmod(uv, 0o755)
        patch = mock.patch.object(uvscript, "_uv", return_value=uv)
        patch.start()
        self.addCleanup(patch.stop)

    def script(self, source, timeout=30.0):
        return uvscript.Script("pkg==1.0", source, timeout=timeout)

    def test_a_list_and_an_object_come_back_parsed(self):
        self.assertEqual(uvscript.run_list(self.script(WRITES_LIST), args=["in", "x"], tmp=self.tmp), [{"n": "x"}])
        self.assertEqual(uvscript.run_dict(self.script(WRITES_OBJECT), args=["in", "y"], tmp=self.tmp), {"n": "y"})

    def test_the_wrong_shape_is_an_error(self):
        with self.assertRaisesRegex(RuntimeError, "something other than a list"):
            uvscript.run_list(self.script(WRITES_OBJECT), args=["in", "x"], tmp=self.tmp)
        with self.assertRaisesRegex(RuntimeError, "something other than an object"):
            uvscript.run_dict(self.script(WRITES_LIST), args=["in", "x"], tmp=self.tmp)

    def test_a_failing_script_reports_the_end_of_its_stderr(self):
        with self.assertRaisesRegex(RuntimeError, "pkg==1.0 failed: model missing"):
            uvscript.run_list(self.script(FAILS), args=["in"], tmp=self.tmp)

    def test_a_script_that_does_not_finish_in_time_is_stopped(self):
        with self.assertRaisesRegex(RuntimeError, "did not finish in 1 s"):
            uvscript.run_list(self.script(HANGS, timeout=1.0), args=["in"], tmp=self.tmp)


if __name__ == "__main__":
    unittest.main()
