import os
import subprocess
import tempfile
import unittest
from unittest import mock

import support

from tacito import free_memory, platforms
from tacito.platforms import System


def on(system: System):
    return mock.patch.object(platforms, "current", return_value=system)


class FreeMemoryTests(support.IsolatedCase):
    def meminfo(self, content: str) -> None:
        path = os.path.join(tempfile.mkdtemp(dir=support.TMP_HOME), "meminfo")
        with open(path, "w", encoding="ascii") as f:
            f.write(content)
        patch = mock.patch.object(free_memory, "MEMINFO", path)
        patch.start()
        self.addCleanup(patch.stop)

    def test_linux_counts_the_memory_the_kernel_can_give(self):
        self.meminfo("MemTotal:       1000 kB\nMemFree:          50 kB\nMemAvailable:    400 kB\n")
        with on(System.LINUX):
            self.assertEqual(free_memory.percentage(), 40)

    def test_linux_without_the_figures_is_unknown(self):
        self.meminfo("MemTotal:       1000 kB\n")
        with on(System.LINUX):
            self.assertIsNone(free_memory.percentage())
        with on(System.LINUX), mock.patch.object(free_memory, "MEMINFO", "/no/such/file"):
            self.assertIsNone(free_memory.percentage())

    def test_macos_reads_memory_pressure(self):
        answer = subprocess.CompletedProcess(["memory_pressure"], 0, "System-wide memory free percentage: 61%\n", "")
        with on(System.MACOS), mock.patch.object(free_memory.subprocess, "run", return_value=answer):
            self.assertEqual(free_memory.percentage(), 61)

    def test_macos_without_the_tool_is_unknown(self):
        with on(System.MACOS), mock.patch.object(free_memory.subprocess, "run", side_effect=FileNotFoundError):
            self.assertIsNone(free_memory.percentage())

    def test_this_system_gives_a_percentage(self):
        self.assertIn(free_memory.percentage(), range(101))


if __name__ == "__main__":
    unittest.main()
