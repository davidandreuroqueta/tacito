import unittest

import support

from tacito import text


class TextTests(support.IsolatedCase):
    def test_strip_dashes(self):
        self.assertEqual(text.strip_dashes("— uno\n– dos — tres\nde 9–10 h"), "- uno\n- dos, tres\nde 9-10 h")
        self.assertEqual(text.strip_dashes("hola —, adiós"), "hola, adiós")

    def test_notes_for_model_drops_images(self):
        self.assertEqual(text.notes_for_model("Ver gráfico\n![](capturas/001.png)\n"), "Ver gráfico\n[screenshot]")

    def test_normalize_words_ignores_case_and_accents(self):
        self.assertEqual(text.normalize_words("La CANCIÓN, modificada"), ["la", "cancion", "modificada"])

    def test_normalize_name_joins_words(self):
        self.assertEqual(text.normalize_name("  José   Pérez "), "jose perez")

    def test_hms(self):
        self.assertEqual(text.hms(3725.9), "01:02:05")


if __name__ == "__main__":
    unittest.main()
