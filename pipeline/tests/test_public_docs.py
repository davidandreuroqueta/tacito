import json
import re
import subprocess
import unittest
from pathlib import Path

import support

from tacito import cli, config

ROOT = Path(__file__).resolve().parents[2]
PIPELINE = ROOT / "pipeline" / "tacito"

FIXTURE_DIRS = ("pipeline/tests/data/",)


def tracked_markdown() -> list[str]:
    try:
        out = subprocess.run(["git", "ls-files", "*.md"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return []

    def is_documentation(p: str) -> bool:
        return (
            (ROOT / p).is_file() and not p.startswith(FIXTURE_DIRS) and not (p.startswith("docs/") and p.count("/") > 1)
        )

    return sorted(p for p in out.splitlines() if is_documentation(p))


PUBLIC_MARKDOWN = tracked_markdown()
REFERENCE_DOCS = ("architecture", "configuration", "plugins", "model-providers", "data-format", "privacy")

FILE_SUFFIXES = {"json", "jsonl", "md", "sqlite", "wav", "m4a", "mp4", "py", "sh", "plist", "lock", "png", "bak"}
NOT_CONFIG = {"live.segments", "meeting.processed", "task.send", "brief.daily", "meeting.meta"}


README_SECTIONS = [
    "Features",
    "Linux and Windows",
    "On your phone",
    "Privacy",
    "Requirements on a Mac",
    "Install from source on a Mac",
    "Configuration",
    "Plugins",
    "Use your meetings from your AI",
    "Architecture",
    "Contributing",
    "License",
]


def readme(name: str) -> str:
    return (ROOT / name).read_text(encoding="utf-8")


def doc(name: str) -> str:
    return (ROOT / "docs" / f"{name}.md").read_text(encoding="utf-8")


def swift_keys() -> set[str]:
    text = "\n".join(
        path.read_text(encoding="utf-8") for path in sorted((ROOT / "Sources" / "TacitoCore").glob("Config*.swift"))
    )
    keys = set()
    for block in re.findall(r"enum CodingKeys: String, CodingKey(?:, \w+)*\s*\{(.*?)\n\s*\}", text, re.S):
        for name, raw in re.findall(r"case (\w+)(?: = \"(\w+)\")?", block):
            keys.add(raw or name)
    return keys - {"background_transcription"}


def config_path_exists(path: str) -> bool:
    node = config.DEFAULTS
    for part in path.split("."):
        if not isinstance(node, dict):
            return False
        if part not in node:
            return not node
        node = node[part]
    return True


@unittest.skipUnless(PUBLIC_MARKDOWN, "needs a git checkout (git ls-files)")
class PublicDocsTest(support.IsolatedCase):
    def test_readmes_are_public_documentation(self):
        self.assertIn("README.md", PUBLIC_MARKDOWN)
        self.assertIn("README.es.md", PUBLIC_MARKDOWN)

    def test_readme_has_the_fixed_sections_in_order(self):
        self.assertEqual(re.findall(r"^## (.+)$", readme("README.md"), re.M), README_SECTIONS)

    def test_spanish_readme_mirrors_the_english_one(self):
        english, spanish = readme("README.md"), readme("README.es.md")
        self.assertEqual(len(re.findall(r"^## ", english, re.M)), len(re.findall(r"^## ", spanish, re.M)))

        def targets(text):
            found = re.findall(r"\]\(([^)\s]+)\)|src=\"([^\"]+)\"", text)
            return {a or b for a, b in found if not re.match(r"(https?:|mailto:|#)", a or b)} - {
                "README.md",
                "README.es.md",
            }

        self.assertEqual(targets(english), targets(spanish))
        self.assertIn("](README.es.md)", english)
        self.assertIn("](README.md)", spanish)

    def test_readme_requirements_carry_the_spec_values(self):
        text = readme("README.md")
        for needle in ("macOS 14.4", "Apple Silicon", "whisper-cpp", "uv", "Ollama", "pyannote", "Hugging Face"):
            self.assertIn(needle, text)

    def test_reference_docs_exist(self):
        for name in REFERENCE_DOCS:
            self.assertTrue((ROOT / "docs" / f"{name}.md").is_file(), name)

    def test_relative_links_resolve(self):
        pattern = re.compile(r"\]\(([^)\s]+)\)|src=\"([^\"]+)\"")
        for rel in PUBLIC_MARKDOWN:
            base = (ROOT / rel).parent
            for md_link, src in pattern.findall((ROOT / rel).read_text(encoding="utf-8")):
                target = md_link or src
                if re.match(r"(https?:|mailto:|#)", target):
                    continue
                path = (base / target.split("#")[0]).resolve()
                self.assertTrue(path.exists(), f"{rel}: {target} does not exist")

    def test_every_config_section_is_documented(self):
        text = doc("configuration")
        for key in config.DEFAULTS:
            self.assertIn(f"`{key}`", text, key)

    def test_every_app_key_is_documented(self):
        text = doc("configuration")
        for key in swift_keys():
            self.assertIn(f"`{key}`", text, key)

    def test_example_config_only_has_real_keys(self):
        example = json.loads((ROOT / "config.example.json").read_text(encoding="utf-8"))
        known = set(config.DEFAULTS) | swift_keys()
        for key, value in example.items():
            self.assertIn(key, known, key)
            if isinstance(value, dict) and key in config.DEFAULTS:
                for sub in value:
                    self.assertTrue(config_path_exists(f"{key}.{sub}"), f"{key}.{sub}")

    def test_config_paths_in_the_docs_exist(self):
        top = set(config.DEFAULTS) | swift_keys()
        token = re.compile(r"`([a-z_]+(?:\.[a-z_]+)+)`")
        for name in REFERENCE_DOCS:
            for path in token.findall(doc(name)):
                if path in NOT_CONFIG or path.rsplit(".", 1)[1] in FILE_SUFFIXES or path.split(".")[0] not in top:
                    continue
                if path.split(".")[0] in config.DEFAULTS:
                    self.assertTrue(config_path_exists(path), f"{name}.md: `{path}` is not a config key")

    def test_every_cli_command_is_documented(self):
        text = doc("data-format")
        for command in cli.COMMANDS:
            self.assertIn(f"`{command}`", text, command)

    def test_commands_in_the_docs_exist(self):
        for rel in PUBLIC_MARKDOWN:
            text = (ROOT / rel).read_text(encoding="utf-8")
            for command in re.findall(r"python -m tacito ([a-z][a-z-]*)", text):
                self.assertIn(command, cli.COMMANDS, f"{rel}: python -m tacito {command}")

    def test_flags_in_the_docs_exist_in_the_code(self):
        sources = "\n".join(
            p.read_text(encoding="utf-8", errors="replace")
            for pattern in ("pipeline/tacito/**/*.py", "scripts/*.sh", "scripts/*.py")
            for p in ROOT.glob(pattern)
        )
        for name in REFERENCE_DOCS:
            for flag in set(re.findall(r"(?<![\w-])(--[a-z][a-z-]+)", doc(name))):
                self.assertIn(flag, sources, f"{name}.md: {flag}")

    def test_privacy_names_every_remote_host(self):
        text = doc("privacy").lower()
        hosts = set()
        for source in PIPELINE.glob("*.py"):
            hosts |= set(re.findall(r"https?://([A-Za-z0-9.-]+)", source.read_text(encoding="utf-8")))
        hosts = {h for h in hosts if h not in ("localhost", "127.0.0.1") and "example" not in h}
        self.assertIn("api.elevenlabs.io", hosts)
        for host in hosts:
            self.assertIn(host.lower(), text, host)
        self.assertIn("huggingface", text)

    def test_privacy_is_honest_about_audio_and_plugins(self):
        text = doc("privacy").lower()
        self.assertIn("elevenlabs", text)
        self.assertIn("no sandbox", text)

    def test_privacy_names_every_provider_and_engine(self):
        text = doc("privacy")
        names = (
            "whisper_cpp",
            "mlx_whisper",
            "parakeet",
            "elevenlabs",
            "claude-code",
            "anthropic",
            "openai-compatible",
        )
        for name in names:
            self.assertIn(f"`{name}`", text, name)

    def test_license_is_mit_with_the_copyright_line(self):
        text = (ROOT / "LICENSE").read_text(encoding="utf-8")
        self.assertTrue(text.startswith("MIT License"))
        self.assertRegex(text, r"(?m)^Copyright \(c\) 2026 \w+ \w+ \w+$")

    def test_code_of_conduct_is_covenant_2_1(self):
        text = (ROOT / "CODE_OF_CONDUCT.md").read_text(encoding="utf-8")
        self.assertIn("version 2.1", text)
        self.assertRegex(text, r"reported to the community leaders responsible for enforcement at\s+\S+@\S+\.com\.")
        self.assertNotIn("[INSERT", text)

    def test_security_points_to_private_reporting(self):
        text = (ROOT / "SECURITY.md").read_text(encoding="utf-8")
        self.assertIn("security/advisories/new", text)
        self.assertIsNone(re.search(r"[\w.+-]+@[\w-]+\.[\w.]+", text))

    def test_issue_forms_are_valid(self):
        folder = ROOT / ".github" / "ISSUE_TEMPLATE"
        config_text = (folder / "config.yml").read_text(encoding="utf-8")
        self.assertIn("blank_issues_enabled: false", config_text)
        self.assertEqual(len(re.findall(r"https://github\.com/davidandreuroqueta/tacito/discussions/", config_text)), 2)
        for name in ("bug_report.yml", "feature_request.yml"):
            text = (folder / name).read_text(encoding="utf-8")
            for key in ("name:", "description:", "labels:", "body:"):
                self.assertIn(key, text, f"{name}: {key}")

    def test_codeowners(self):
        self.assertEqual((ROOT / ".github" / "CODEOWNERS").read_text(encoding="utf-8"), "* @davidandreuroqueta\n")

    def test_readme_describes_the_build_script_wait_exactly(self):
        text = readme("README.md")
        self.assertNotIn("script waits instead of building", text)
        self.assertIn("stops with a message", text)

    def test_authored_docs_have_no_long_dashes(self):
        for rel in PUBLIC_MARKDOWN:
            if rel == "CODE_OF_CONDUCT.md":
                continue
            text = (ROOT / rel).read_text(encoding="utf-8")
            self.assertNotIn("—", text, rel)
            self.assertNotIn("–", text, rel)


if __name__ == "__main__":
    unittest.main()
