import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path

import support

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "version.sh"
GIT_ID = [
    "-c",
    "user.name=t",
    "-c",
    "user.email=t@example.invalid",
    "-c",
    "commit.gpgsign=false",
    "-c",
    "tag.gpgsign=false",
]


def git(repo: str, *args: str) -> None:
    subprocess.run(["git", *GIT_ID, "-C", repo, *args], check=True, capture_output=True)


def run(repo: str) -> str:
    return subprocess.run(["bash", str(SCRIPT), repo], check=True, capture_output=True, text=True).stdout.strip()


@unittest.skipIf(support.WINDOWS, "the script only builds the macOS app")
class VersionScriptTests(support.IsolatedCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.tmp = self._tmp.name

    def repo(self, commits: int) -> str:
        git(self.tmp, "init", "-q")
        for _ in range(commits):
            git(self.tmp, "commit", "-q", "--allow-empty", "-m", "c")
        return self.tmp

    def test_without_a_git_repository(self):
        self.assertEqual(run(self.tmp), "0.0.0 0")

    def test_without_tags(self):
        self.assertEqual(run(self.repo(2)), "0.0.0 2")

    def test_on_the_tag(self):
        repo = self.repo(1)
        git(repo, "tag", "v0.1.0")
        self.assertEqual(run(repo), "0.1.0 1")

    def test_commits_after_the_tag(self):
        repo = self.repo(1)
        git(repo, "tag", "v0.1.0")
        git(repo, "commit", "-q", "--allow-empty", "-m", "c")
        git(repo, "commit", "-q", "--allow-empty", "-m", "c")
        self.assertEqual(run(repo), "0.1.0 3")

    def test_prerelease_suffix_is_dropped(self):
        repo = self.repo(1)
        git(repo, "tag", "v0.2.0-rc.1")
        self.assertEqual(run(repo), "0.2.0 1")

    def test_other_tags_are_ignored(self):
        repo = self.repo(1)
        git(repo, "tag", "nightly")
        git(repo, "tag", "v1")
        self.assertEqual(run(repo), "0.0.0 1")

    def test_info_plist_carries_the_placeholder(self):
        with open(ROOT / "Resources" / "Info.plist", "rb") as f:
            plist = plistlib.load(f)
        self.assertEqual(plist["CFBundleShortVersionString"], "0.0.0")
        self.assertEqual(plist["CFBundleVersion"], "0")

    def test_build_script_stamps_the_version(self):
        text = (ROOT / "scripts" / "build-app.sh").read_text(encoding="utf-8")
        self.assertIn("scripts/version.sh", text)
        self.assertIn("CFBundleShortVersionString", text)


if __name__ == "__main__":
    unittest.main()
