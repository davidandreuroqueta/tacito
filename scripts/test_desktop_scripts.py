import importlib.util
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import ModuleType
from unittest import mock

from desktop_usage import processes
from desktop_usage.processes import Process, Usage

SCRIPTS = Path(__file__).resolve().parent
MEGABYTE = 1024 * 1024


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), SCRIPTS / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


measure_desktop = load("measure-desktop")
stage_desktop = load("stage-desktop")


def process(pid: int, parent: int, cpu: float = 0.0, started: float = 5.0) -> Process:
    return Process(pid, parent, f"p{pid}", MEGABYTE, MEGABYTE, cpu, started)


class UsageTests(unittest.TestCase):
    def test_only_the_app_and_its_descendants_are_counted(self):
        everyone = [process(1, 0), process(7, 1), process(9, 8), process(8, 7), process(10, 1)]
        self.assertEqual([member.pid for member in processes.family(everyone, 7)], [7, 8, 9])
        self.assertEqual(processes.family(everyone, 99), [])

    def test_a_process_older_than_the_app_only_reuses_a_number(self):
        everyone = [process(7, 1), process(8, 7, started=4.0), process(9, 7, started=6.0)]
        self.assertEqual([member.pid for member in processes.family(everyone, 7)], [7, 9])

    def test_the_cpu_is_what_was_spent_between_the_two_looks(self):
        found = processes.usage([process(7, 1, 2.0)], [process(7, 1, 2.5), process(8, 7, 9.0)], 10)
        self.assertEqual([row.cpu_percent for row in found], [5.0, 0.0])

    def test_windows_answers_are_read(self):
        answer = [
            {
                "ProcessId": 4,
                "ParentProcessId": 1,
                "Name": "tacito.exe",
                "WorkingSetSize": MEGABYTE,
                "KernelModeTime": 10_000_000,
                "UserModeTime": 5_000_000,
                "Started": 7.0,
            }
        ]
        found = processes.windows_processes(json.dumps(answer))
        self.assertEqual(found, [Process(4, 1, "tacito.exe", MEGABYTE, MEGABYTE, 1.5, 7.0)])

    @unittest.skipIf(os.name == "nt", "there is no /proc")
    def test_a_process_whose_name_has_spaces_and_parentheses_is_read(self):
        with tempfile.TemporaryDirectory() as root:
            folder = Path(root) / "12"
            folder.mkdir()
            (Path(root) / "self").mkdir()
            (folder / "stat").write_text("12 (a (b) c) S 3 0 0 0 0 0 0 0 0 0 150 50 0 0 20 0 1 0 900 0")
            (folder / "status").write_text("Name:\ta (b) c\nVmRSS:\t      8 kB\n")
            (folder / "smaps_rollup").write_text("Rss: 8 kB\nPss: 5 kB\n")
            (found,) = processes.processes(Path(root))
        self.assertEqual((found.pid, found.parent, found.name, found.started), (12, 3, "a (b) c", 900))
        self.assertEqual((found.cpu_seconds, found.memory, found.shared_fairly), (2.0, 8 * 1024, 5 * 1024))


class MeasureTests(unittest.TestCase):
    def test_the_budget_at_rest_is_one_small_silent_process(self):
        small = Usage("tacito", 15 * MEGABYTE, 8 * MEGABYTE, 0.0)
        self.assertEqual(measure_desktop.problems([small]), [])
        heavy = Usage("tacito", 41 * MEGABYTE, 8 * MEGABYTE, 1.0)
        self.assertEqual(len(measure_desktop.problems([heavy])), 2)
        self.assertEqual(len(measure_desktop.problems([small, small])), 1)
        self.assertEqual(len(measure_desktop.problems([])), 1)

    def test_the_table_adds_up(self):
        row = Usage("tacito", 2 * MEGABYTE, MEGABYTE, 0.5)
        self.assertEqual(measure_desktop.table("At rest", [row, row]).splitlines()[-1], "| total | 4.0 | 2.0 | 1.00 |")

    def test_the_measured_app_never_sees_the_folders_of_the_user(self):
        environment = measure_desktop.isolated(Path("/measured"), {"HOME": "/home/sam", "PATH": "/bin"})
        self.assertNotIn("/home/sam", environment.values())
        self.assertEqual(environment["PATH"], "/bin")


class StageTests(unittest.TestCase):
    def test_the_package_carries_the_tracked_files_without_tests(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in ("pipeline/tacito/cli.py", "pipeline/tests/test_cli.py", "plugins/slack/server.py", "LICENSE"):
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_text(name)
            (root / "pipeline/secret.txt").write_text("not tracked")
            subprocess.run(["git", "init", "-q", folder], check=True)
            tracked = ["pipeline/tacito", "pipeline/tests", "plugins", "LICENSE"]
            subprocess.run(["git", "-C", folder, "add", *tracked], check=True)
            (root / "built").mkdir()
            (root / "built" / "tacito-window.exe").write_text("program")
            target = root / "package"
            (target / "resources" / "old").mkdir(parents=True)
            count = stage_desktop.stage(root, root / "built", target, "x86_64-pc-windows-msvc")
            found = sorted(path.relative_to(target).as_posix() for path in target.rglob("*") if path.is_file())
        self.assertEqual(count, 3)
        self.assertEqual(
            found,
            [
                "resources/LICENSE",
                "resources/pipeline/tacito/cli.py",
                "resources/plugins/slack/server.py",
                "tacito-window-x86_64-pc-windows-msvc.exe",
            ],
        )

    def test_the_target_is_the_one_rust_builds_for(self):
        answer = mock.Mock(stdout="rustc 1.100.1\nhost: x86_64-unknown-linux-gnu\nrelease: 1.100.1\n")
        with mock.patch.object(stage_desktop.subprocess, "run", return_value=answer):
            self.assertEqual(stage_desktop.host_triple(), "x86_64-unknown-linux-gnu")


if __name__ == "__main__":
    unittest.main()
