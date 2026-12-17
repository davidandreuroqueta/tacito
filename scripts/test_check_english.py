import importlib.util
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

from english_check import inspection, vocabulary

SCRIPT = Path(__file__).resolve().parent / "check-english.py"
spec = importlib.util.spec_from_file_location("check_english", SCRIPT)
check_english = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check_english)


class LiteralTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="check-english-"))

    def tearDown(self):
        for path in sorted(self.root.rglob("*"), reverse=True):
            path.rmdir() if path.is_dir() else path.unlink()
        self.root.rmdir()

    def write(self, rel: str, text: str) -> Path:
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def run_main(self, *argv: str) -> tuple[int, list[str]]:
        out = io.StringIO()
        with redirect_stdout(out):
            status = check_english.main(list(argv))
        return status, [line for line in out.getvalue().splitlines() if line]

    def literal_hits(self, rel: str, text: str) -> list[str]:
        path = self.write(rel, text)
        return [line.split(f"{path}:", 1)[1] for line in inspection.inspect_literals(path)]

    def test_python_log_message_in_spanish(self):
        hits = self.literal_hits("a.py", 'import logging\nlogging.info("No hay reuniones para procesar")\n')
        self.assertIn("2: reuniones", hits)
        self.assertIn("2: procesar", hits)

    def test_python_accents_in_f_string_and_docstring(self):
        hits = self.literal_hits("a.py", 'def f(n):\n    """Devuelve la sesión."""\n    return f"{n} minutos más"\n')
        self.assertIn("2: ó", hits)
        self.assertIn("3: á", hits)

    def test_python_multiline_string_reports_the_right_line(self):
        hits = self.literal_hits("a.py", 'TEXT = """\nfine\nla carpeta\n"""\n')
        self.assertEqual(hits, ["3: carpeta"])

    def test_python_identifiers_and_comments_are_not_literals(self):
        self.assertEqual(self.literal_hits("a.py", "carpeta = 1  # carpeta\n"), [])

    def test_english_literals_and_the_brand_pass(self):
        self.assertEqual(
            self.literal_hits("a.py", 'print("Tácito: no meetings to process, motor ok, «quoted»", "por")\n'), []
        )

    def test_swift_literal_and_interpolation(self):
        source = 'let a = "Grabando \\(count) reuniones"\nlet b = "\\(x ? "si" : "fine") folder"\n'
        hits = self.literal_hits("A.swift", source)
        self.assertEqual(hits, ["1: grabando", "1: reuniones"])

    def test_swift_raw_and_multiline_strings(self):
        source = 'let a = #"sin "comillas""#\nlet b = """\n  ok\n  el título\n  """\n'
        hits = self.literal_hits("A.swift", source)
        self.assertEqual(hits, ["1: sin", "4: titulo", "4: í"])

    def test_rust_strings_outside_the_tests_are_read(self):
        source = (
            "const QUOTE: char = '\"';\n"
            'log!("la carpeta {carpeta}");\n'
            'let text = r#"una "carpeta""#;\n'
            "fn carpeta<'a>() {}\n"
            '#[cfg(test)]\nmod tests {\n    const TITLE: &str = "Reunión";\n}\n'
        )
        self.assertEqual(self.literal_hits("a.rs", source), ["2: carpeta", "3: carpeta", "3: una"])

    def test_interface_strings_and_templates_are_read(self):
        source = (
            'const address = "https://example.org/x";\nconst text = `la ${carpeta} carpeta`;\n<p>{t("Sesión")}</p>\n'
        )
        self.assertEqual(self.literal_hits("a.svelte", source), ["2: carpeta", "3: sesion", "3: ó"])

    def test_rust_and_interface_names_are_definitions(self):
        self.write("desktop/a.rs", 'fn carpeta() {}\nrun("carpeta");\n')
        self.write("desktop/b.svelte", "<p>carpeta</p>\n<style>\n  .carpeta {\n")
        self.write("desktop/target/c.rs", "fn carpeta() {}\n")
        status, lines = self.run_main("--definitions", str(self.root))
        self.assertEqual(status, 1)
        self.assertEqual([line.rsplit("/", 1)[1] for line in lines], ["a.rs:1: carpeta", "b.svelte:3: carpeta"])

    def test_whole_literals_from_the_legacy_table_pass_only_in_legacy_readers(self):
        tokens = frozenset({"resumen.json", "vivo/estado.json", "vivo", "tareas"})
        source = 'A = ["resumen.json", "tareas"]\nB = "vivo/estado.json"\nC = "las tareas de hoy"\n'
        with mock.patch.object(vocabulary, "LEGACY_TOKENS", tokens):
            reader = self.literal_hits("pipeline/tacito/legacy_reader.py", source)
            other = self.literal_hits("pipeline/tacito/summary.py", source)
        self.assertEqual(reader, ["3: hoy", "3: las", "3: tareas"])
        self.assertIn("1: tareas", other)
        self.assertIn("1: resumen", other)

    def test_legacy_tokens_include_every_path_component(self):
        path = self.write("legacy.json", '{"files": {"live/state.json": "vivo/estado.json"}, "kinds": ["x[].nombre"]}')
        tokens = vocabulary.load_legacy_tokens(path)
        self.assertTrue({"vivo/estado.json", "vivo", "estado", "json", "nombre", "files"} <= tokens)

    def test_a_missing_legacy_table_allows_nothing(self):
        self.assertEqual(vocabulary.load_legacy_tokens(self.root / "missing.json"), frozenset())

    def test_swift_comments_are_not_literals(self):
        source = '// "reuniones"\n/* "carpeta" /* nested */ "notas" */\nlet x = "fine"\n'
        self.assertEqual(self.literal_hits("A.swift", source), [])

    def test_allowlisted_files_are_skipped(self):
        self.write("Sources/TacitoCore/LegacyKeys.swift", 'let a = "hoy"\n')
        self.write("Tests/ContractSamples/legacy-v2/sample.py", 'A = "hoy"\n')
        self.write("Sources/TacitoCore/Ok.swift", 'let a = "hoy"\n')
        status, lines = self.run_main("--literals", str(self.root))
        self.assertEqual(status, 1)
        self.assertEqual(len(lines), 1)
        self.assertIn("Ok.swift:1: hoy", lines[0])

    def test_clean_tree_exits_zero(self):
        self.write("a.py", 'print("all good")\n')
        self.assertEqual(self.run_main("--literals", str(self.root)), (0, []))

    def test_definitions_mode_ignores_literals(self):
        self.write("a.py", 'x = "carpeta"\ndef carpeta():\n    pass\n')
        status, lines = self.run_main("--definitions", str(self.root))
        self.assertEqual(status, 1)
        self.assertEqual([line.rsplit(":", 2)[1:] for line in lines], [["2", " carpeta"]])

    def test_names_mode_reads_stdin_list(self):
        status, lines = self.run_main("--names", "pipeline/tacito/reuniones.py", "pipeline/tacito/meetings.py")
        self.assertEqual(status, 1)
        self.assertEqual(lines, ["pipeline/tacito/reuniones.py: reuniones"])


class WordListTests(unittest.TestCase):
    def test_homographs_are_names_but_not_literal_words(self):
        self.assertIn("motor", vocabulary.WORDS)
        self.assertNotIn("motor", vocabulary.LITERAL_WORDS)
        self.assertIn("para", vocabulary.LITERAL_WORDS)


class AllowlistTests(unittest.TestCase):
    def test_every_allowlisted_entry_exists_and_says_why(self):
        data = json.loads(inspection.ALLOWLIST.read_text(encoding="utf-8"))
        root = inspection.ALLOWLIST.parent.parent
        for entry in data["files"] + data["literals"]:
            self.assertTrue((root / entry["path"]).is_file(), entry["path"])
            self.assertTrue(entry["why"].strip(), entry["path"])
        for entry in data["literals"]:
            self.assertIn(f'"{entry["literal"]}"', (root / entry["path"]).read_text(encoding="utf-8"), entry)

    def test_allowlisted_literal_passes_only_in_its_file(self):
        path = Path("Sources/TacitoCore/After.swift")
        self.assertTrue(inspection.allowed_literal(path, "Asunto:"))
        self.assertFalse(inspection.allowed_literal(Path("Sources/TacitoCore/Other.swift"), "Asunto:"))
        self.assertFalse(inspection.allowed_literal(path, "Asunto: hola"))


if __name__ == "__main__":
    unittest.main()
