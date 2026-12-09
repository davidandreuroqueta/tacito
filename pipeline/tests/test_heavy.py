import multiprocessing
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

import support

from tacito import config, heavy


def _contend(locks, holders, signals):
    go, seen = signals
    config.replace(config.merged(config.DEFAULTS, {"heavy": {"locks": locks, "max": 1, "min_free_memory_pct": 0}}))
    go.wait(30)
    with heavy.heavy_slot("job", max_wait=60, poll_s=0.01):
        mine = os.path.join(holders, str(os.getpid()))
        os.mkdir(mine)
        seen.put(len(os.listdir(holders)))
        os.rmdir(mine)


class HeavySlotConcurrencyTests(support.IsolatedCase):
    def test_processes_racing_for_one_slot_never_hold_it_together(self):
        tmp = tempfile.mkdtemp(prefix="tacito-heavy-race-")
        self.addCleanup(shutil.rmtree, tmp, ignore_errors=True)
        locks, holders = os.path.join(tmp, ".locks"), os.path.join(tmp, "holders")
        os.makedirs(holders)
        go, seen = multiprocessing.Event(), multiprocessing.Queue()
        workers = [multiprocessing.Process(target=_contend, args=(locks, holders, (go, seen))) for _ in range(8)]
        for w in workers:
            w.start()
        go.set()
        counts = [seen.get(timeout=60) for _ in workers]
        for w in workers:
            w.join(60)
        self.assertEqual(counts, [1] * len(workers))
        self.assertEqual(os.listdir(locks), [".semaphore.lock"])


class HeavySlotTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-heavy-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.locks = os.path.join(self.tmp, ".locks")
        support.use_config(self, {"heavy": {"locks": self.locks, "max": 1, "min_free_memory_pct": 0}})

    def test_orphan_slots_are_released(self):
        os.makedirs(self.locks)
        dead = subprocess.run([sys.executable, "-c", "import os; print(os.getpid())"], capture_output=True, text=True)
        for name in (f"slot-transcripcion-{int(dead.stdout)}", "slot-build", f"slot-live-{os.getppid()}"):
            os.mkdir(os.path.join(self.locks, name))
        heavy._clean_orphan_slots(self.locks)
        self.assertEqual(sorted(os.listdir(self.locks)), ["slot-build", f"slot-live-{os.getppid()}"])

    def test_build_slots_in_the_numbered_format_are_understood(self):
        os.makedirs(self.locks)
        dead = subprocess.run([sys.executable, "-c", "import os; print(os.getpid())"], capture_output=True, text=True)
        for index, pid in ((0, int(dead.stdout)), (1, os.getppid())):
            os.mkdir(os.path.join(self.locks, f"slot-{index}"))
            with open(os.path.join(self.locks, f"slot-{index}", "pid"), "w") as f:
                f.write(f"{pid}\n")
        old = os.path.join(self.locks, "slot-2")
        os.mkdir(old)
        os.utime(old, (0, 0))
        heavy._clean_orphan_slots(self.locks)
        self.assertEqual(os.listdir(self.locks), ["slot-1"])

    def test_slot_is_held_inside_and_released_after(self):
        with heavy.heavy_slot("job"):
            self.assertEqual(self.slots(), [f"slot-job-{os.getpid()}"])
        self.assertEqual(self.slots(), [])

    def slots(self):
        return [x for x in os.listdir(self.locks) if not x.startswith(".")]

    def test_full_semaphore_times_out(self):
        os.makedirs(os.path.join(self.locks, f"slot-other-{os.getppid()}"))
        with self.assertRaises(TimeoutError), heavy.heavy_slot("job", max_wait=0.1):
            self.fail("must not get a slot")

    def test_low_memory_waits_and_then_times_out(self):
        with (
            mock.patch.object(heavy, "free_memory", return_value=3),
            mock.patch.dict(heavy.config.current()["heavy"], {"min_free_memory_pct": 25}),
            self.assertRaises(TimeoutError),
            heavy.heavy_slot("job", max_wait=0.1),
        ):
            self.fail("must not get a slot")

    def test_free_memory_is_none_when_the_tool_is_missing(self):
        with mock.patch.object(heavy.subprocess, "run", side_effect=FileNotFoundError):
            self.assertIsNone(heavy.free_memory())


if __name__ == "__main__":
    unittest.main()
