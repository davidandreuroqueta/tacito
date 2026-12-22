import contextlib
import io
import json
import unittest

import support

from tacito import json_line


def run(command, args=()):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = json_line.run(command, list(args))
    [line] = out.getvalue().splitlines()
    return code, json.loads(line), err.getvalue()


class RunTests(support.IsolatedCase):
    def test_a_command_prints_its_answer_and_nothing_else_on_stdout(self):
        def command(args):
            def produce():
                print("a stray line")
                return {"ok": True, "args": args}

            return produce

        self.assertEqual(run(command, ["a"]), (0, {"ok": True, "args": ["a"]}, "a stray line\n"))

    def test_bad_usage_exits_two_and_a_failure_exits_one(self):
        def refused(args):
            raise ValueError("usage: x")

        def failing(args):
            def produce():
                raise RuntimeError("it broke")

            return produce

        self.assertEqual(run(refused)[:2], (2, {"ok": False, "error": "usage: x"}))
        self.assertEqual(run(failing)[:2], (1, {"ok": False, "error": "it broke"}))

    def test_an_error_without_text_says_its_name_and_a_long_one_is_cut(self):
        self.assertEqual(json_line.failure(KeyError()), {"ok": False, "error": "KeyError"})
        self.assertEqual(len(json_line.failure(RuntimeError("x" * 1000))["error"]), json_line.MAX_ERROR_CHARS)


if __name__ == "__main__":
    unittest.main()
