import multiprocessing
import os
import shutil
import tempfile
import time
import unittest

import support

from tacito import files, storage


def _hold_lock(path, ready, release):
    with files.file_lock(path):
        ready.set()
        release.wait(30)


class AtomicWriteTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-files-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)

    def test_write_json_atomic_leaves_no_temporary_file(self):
        path = os.path.join(self.tmp, "x.json")
        files.write_json_atomic(path, {"k": "ñ"})
        files.write_json_atomic(path, {"k": "ñ2"}, indent=2)
        self.assertEqual(os.listdir(self.tmp), ["x.json"])
        self.assertEqual(storage.read_json(path, None), {"k": "ñ2"})

    def test_write_json_atomic_removes_temporary_file_when_writing_fails(self):
        path = os.path.join(self.tmp, "x.json")
        files.write_json_atomic(path, {"k": 1})
        with self.assertRaises(TypeError):
            files.write_json_atomic(path, {"k": object()})
        self.assertEqual(os.listdir(self.tmp), ["x.json"])
        self.assertEqual(storage.read_json(path, None), {"k": 1})

    def test_rewriting_keeps_the_mode_of_the_existing_file(self):
        path = os.path.join(self.tmp, "x.md")
        files.write_text_atomic(path, "a")
        support.assert_mode(self, path, 0o600)
        os.chmod(path, 0o640)
        files.write_text_atomic(path, "b")
        support.assert_mode(self, path, 0o640)

    def test_closing_a_path_to_others_keeps_what_the_user_can_do(self):
        path = os.path.join(self.tmp, "x.sh")
        files.write_text_atomic(path, "a")
        os.chmod(path, 0o755)
        files.close_to_others(path)
        support.assert_mode(self, path, 0o700)
        files.close_to_others(os.path.join(self.tmp, "missing"))


class FileLockTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-lock-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.path = os.path.join(self.tmp, ".lock")
        self.ready, self.release = multiprocessing.Event(), multiprocessing.Event()
        self.holder = multiprocessing.Process(target=_hold_lock, args=(self.path, self.ready, self.release))
        self.holder.start()
        self.addCleanup(self.holder.join, 30)
        self.addCleanup(self.release.set)
        self.assertTrue(self.ready.wait(30))

    def test_a_held_lock_is_not_taken_without_waiting(self):
        with files.file_lock(self.path, timeout=0) as held:
            self.assertFalse(held)

    def test_a_bounded_wait_gives_up_and_reports_each_wait(self):
        waits = []
        started = time.monotonic()
        with files.file_lock(self.path, timeout=0.2, on_wait=lambda: waits.append(1)) as held:
            self.assertFalse(held)
        self.assertGreaterEqual(time.monotonic() - started, 0.2)
        self.assertTrue(waits)

    def test_the_lock_is_taken_once_the_holder_releases_it(self):
        self.release.set()
        self.holder.join(30)
        with files.file_lock(self.path, timeout=0) as held:
            self.assertTrue(held)


if __name__ == "__main__":
    unittest.main()
