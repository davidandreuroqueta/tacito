import fcntl
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from tacito import config, heavy, legacy

STEPS = Path(__file__).resolve().parent / "build-app-steps.sh"


def run_steps(snippet: str, *args: str, env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["/bin/bash", "-c", f'source "{STEPS}"; {snippet}', "steps", *args],
        capture_output=True,
        text=True,
        env={**os.environ, **(env or {})},
        timeout=30,
    )


def bash(*args: str, env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    return run_steps('"$@"', *args, env=env)


def dead_pid() -> int:
    proc = subprocess.Popen(["true"])
    proc.wait()
    return proc.pid


class HeavySlotTests(unittest.TestCase):
    def setUp(self):
        self.locks = Path(tempfile.mkdtemp(prefix="tacito-locks-"))

    def tearDown(self):
        subprocess.run(["rm", "-rf", str(self.locks)], check=True)

    def hold(self, index: int, pid: int | None) -> Path:
        slot = self.locks / f"slot-{index}"
        slot.mkdir()
        if pid is not None:
            (slot / "pid").write_text(f"{pid}\n")
        return slot

    def test_waits_for_the_pipeline_semaphore_lock_and_records_the_owner(self):
        env = {"HEAVY_SLOT_POLL_S": "0"}
        with open(self.locks / ".semaphore.lock", "a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            held = bash("try_heavy_slot_locked", str(self.locks), "3", str(os.getpid()), env=env)
        self.assertNotEqual(held.returncode, 0)
        self.assertEqual(list(self.locks.glob("slot-*")), [])
        free = bash("try_heavy_slot_locked", str(self.locks), "3", str(os.getpid()), env=env)
        self.assertEqual(free.returncode, 0, free.stderr)
        self.assertEqual(Path(free.stdout.strip()).name, f"slot-build-{os.getpid()}")

    def test_names_its_slot_after_the_owner_like_the_pipeline_does(self):
        self.hold(0, os.getpid())
        proc = bash("try_heavy_slot", str(self.locks), "3", "4242")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(Path(proc.stdout.strip()).name, "slot-build-4242")
        self.assertRegex("slot-build-4242", heavy.SLOT_WITH_PID)

    def test_fails_when_every_slot_is_held_by_a_live_process(self):
        self.hold(0, os.getpid())
        self.hold(1, os.getpid())
        proc = bash("try_heavy_slot", str(self.locks), "2")
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(proc.stdout, "")

    def test_reclaims_a_legacy_slot_whose_process_is_gone(self):
        self.hold(0, dead_pid())
        proc = bash("try_heavy_slot", str(self.locks), "1", "4242")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual([p.name for p in self.locks.iterdir()], ["slot-build-4242"])
        self.assertIn("slot-0", proc.stderr)

    def test_a_young_slot_without_pid_is_still_busy(self):
        self.hold(0, None)
        proc = bash("try_heavy_slot", str(self.locks), "1")
        self.assertEqual(proc.returncode, 1)

    def test_an_old_slot_without_pid_is_stale(self):
        self.hold(0, None)
        proc = bash("try_heavy_slot", str(self.locks), "1", env={"STALE_SLOT_WITHOUT_PID_S": "0"})
        self.assertEqual(proc.returncode, 0, proc.stderr)

    def test_a_pipeline_slot_of_a_live_process_counts_and_stays(self):
        other = self.locks / f"slot-transcription-{os.getpid()}"
        other.mkdir()
        proc = bash("try_heavy_slot", str(self.locks), "1", env={"STALE_SLOT_WITHOUT_PID_S": "0"})
        self.assertEqual(proc.returncode, 1)
        self.assertTrue(other.exists())

    def test_pipeline_slots_of_dead_processes_are_reclaimed(self):
        for _ in range(2):
            (self.locks / f"slot-transcription-{dead_pid()}").mkdir()
        proc = bash("try_heavy_slot", str(self.locks), "2", "4242")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual([p.name for p in self.locks.iterdir()], ["slot-build-4242"])

    def test_the_pipeline_reclaims_the_slot_of_a_killed_build(self):
        proc = bash("try_heavy_slot", str(self.locks), "3", str(dead_pid()))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.hold(0, dead_pid())
        live = self.locks / f"slot-build-{os.getpid()}"
        live.mkdir()
        heavy._clean_orphan_slots(str(self.locks))
        self.assertEqual([p.name for p in self.locks.iterdir()], [live.name])

    def test_release_removes_only_a_slot_owned_by_this_shell(self):
        foreign = self.hold(0, os.getpid())
        self.assertEqual(bash("release_heavy_slot", str(foreign)).returncode, 0)
        self.assertTrue(foreign.exists())
        own = run_steps('slot="$(try_heavy_slot "$1" 2)"; release_heavy_slot "$slot"; ls "$1"', str(self.locks))
        self.assertEqual(own.returncode, 0, own.stderr)
        self.assertEqual(own.stdout.split(), ["slot-0"])


class InstallConfigTests(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="tacito-home-"))
        self.legacy = self.home / config.LEGACY_CONFIG_DIR.removeprefix("~/") / "config.json"
        self.config = self.home / config.CONFIG_DIR.removeprefix("~/") / "config.json"
        self.env = {"HOME": str(self.home), "TACITO_CONFIG": str(self.home / "elsewhere.json")}

    def tearDown(self):
        subprocess.run(["rm", "-rf", str(self.home)], check=True)

    def write_legacy(self, content: str) -> None:
        self.legacy.parent.mkdir(parents=True)
        self.legacy.write_text(content)

    def test_migrates_the_legacy_config_with_the_real_package(self):
        renames = legacy.TABLE["kinds"]["config"]["rename"]
        old_key = next(old for old, new in renames.items() if new == "meetings_dir")
        self.write_legacy(json.dumps({old_key: "~/Invented/meetings", "python": "/old/python"}))
        proc = bash("migrate_legacy_config", sys.executable, env=self.env)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        migrated = json.loads(self.config.read_text())
        self.assertEqual(migrated["meetings_dir"], "~/Invented/meetings")
        self.assertTrue(self.legacy.exists())

    def test_a_failed_migration_exits_non_zero_and_says_why(self):
        self.write_legacy("{not json")
        proc = bash("migrate_legacy_config", sys.executable, env=self.env)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("config migration", proc.stderr)
        self.assertFalse(self.config.exists())

    def test_points_the_config_at_the_python_with_the_real_package(self):
        self.config.parent.mkdir(parents=True)
        self.config.write_text(json.dumps({"python": "/old/python"}))
        first = bash("point_config_at_python", sys.executable, str(self.config), env=self.env)
        again = bash("point_config_at_python", sys.executable, str(self.config), env=self.env)
        self.assertEqual((first.returncode, first.stdout.strip()), (0, "True"), first.stderr)
        self.assertEqual((again.returncode, again.stdout.strip()), (0, "False"), again.stderr)
        self.assertEqual(json.loads(self.config.read_text())["python"], sys.executable)
        self.assertEqual(json.loads(self.config.with_suffix(".json.bak").read_text())["python"], "/old/python")

    def test_pointing_a_missing_config_fails_and_says_why(self):
        proc = bash("point_config_at_python", sys.executable, str(self.config), env=self.env)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("could not update", proc.stderr)


class SwapAppTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="tacito-swap-"))
        self.stage = self.root / "stage"
        self.stage.mkdir()
        self.dest = self.root / "Applications" / "Tacito.app"

    def tearDown(self):
        subprocess.run(["rm", "-rf", str(self.root)], check=True)

    def make_app(self, path: Path, version: str) -> None:
        (path / "Contents").mkdir(parents=True)
        (path / "Contents" / "version").write_text(version)

    def version(self) -> str:
        return (self.dest / "Contents" / "version").read_text()

    def test_installs_when_nothing_is_installed(self):
        staged = self.stage / "Tacito.app"
        self.make_app(staged, "new")
        self.assertEqual(bash("swap_app", str(staged), str(self.dest)).returncode, 0)
        self.assertEqual(self.version(), "new")

    def test_replaces_the_installed_app_and_leaves_no_copy_behind(self):
        self.make_app(self.dest, "old")
        staged = self.stage / "Tacito.app"
        self.make_app(staged, "new")
        self.assertEqual(bash("swap_app", str(staged), str(self.dest)).returncode, 0)
        self.assertEqual(self.version(), "new")
        self.assertEqual(list(self.stage.iterdir()), [])

    def test_keeps_the_installed_app_when_the_new_one_cannot_be_moved(self):
        self.make_app(self.dest, "old")
        missing = self.stage / "Tacito.app"
        self.assertEqual(bash("swap_app", str(missing), str(self.dest)).returncode, 1)
        self.assertEqual(self.version(), "old")


if __name__ == "__main__":
    unittest.main()
