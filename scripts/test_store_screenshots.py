import importlib.util
import json
import re
import tempfile
import unittest
from pathlib import Path
from types import ModuleType
from unittest import mock

SCRIPT = Path(__file__).resolve().parent / "compose-store-screenshots.py"


def load() -> ModuleType:
    spec = importlib.util.spec_from_file_location("compose_store_screenshots", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


screenshots = load()


class StoreScreenshotTests(unittest.TestCase):
    def test_both_languages_have_the_same_captions(self):
        captions = json.loads((screenshots.STORE / "captions.json").read_text(encoding="utf-8"))
        self.assertEqual(set(captions), set(screenshots.LANGUAGES))
        self.assertEqual(captions["es"].keys(), captions["en"].keys())

    def test_every_image_of_the_page_exists(self):
        for language in screenshots.LANGUAGES:
            found = re.findall(r'src="file://([^"]+)"', screenshots.page(language, 0))
            self.assertEqual(len(found), len(screenshots.SCREENS) + 1)
            for name in found:
                self.assertTrue(Path(name).is_file(), name)

    def test_the_card_quotes_the_transcript_of_the_samples(self):
        page = screenshots.page("en", 2)
        self.assertIn("<b>6:48</b>What we would like is to see the stops on one screen", page)

    def test_each_panel_is_a_window_further_along_the_same_strip(self):
        first, second = (screenshots.page("es", panel) for panel in (0, 1))
        self.assertIn("translateX(-0px)", first)
        self.assertEqual(first.replace("translateX(-0px)", "translateX(-1320px)"), second)

    def test_the_wave_reaches_the_end_of_the_strip(self):
        left = [int(x) for x in re.findall(r'<rect x="(\d+)"', screenshots.wave())]
        self.assertGreater(left[-1] + screenshots.WAVE_STEP, screenshots.WIDTH * len(screenshots.PANELS))

    def test_a_browser_that_paints_nothing_is_a_failure(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch("subprocess.run"), mock.patch("sys.stderr"):
            self.assertEqual(screenshots.main(["--out", folder, "--language", "es"]), 1)


if __name__ == "__main__":
    unittest.main()
