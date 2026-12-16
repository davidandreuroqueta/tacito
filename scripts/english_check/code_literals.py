from __future__ import annotations

import re
from collections.abc import Iterator

RUST_TOKEN = re.compile(
    r"""(?P<comment>//[^\n]*)|r(?P<hashes>\#*)"(?P<raw>.*?)"(?P=hashes)|"(?P<text>(?:\\.|[^"\\])*)"|'(?:\\.|[^'\\])'""",
    re.DOTALL,
)
WEB_TOKEN = re.compile(
    r"""(?P<comment>(?<!:)//[^\n]*)|"(?P<text>(?:\\.|[^"\\])*)"|`(?P<raw>(?:\\.|[^`\\])*)`""",
    re.DOTALL,
)
RUST_TESTS = re.compile(r"^#\[cfg\((?:test|all\(test[^\n]*)\)\]\nmod ", re.MULTILINE)
PLACEHOLDER = re.compile(r"\$\{[^{}]*\}|\{[^{} ]*\}")


def code_literals(source: str, suffix: str) -> Iterator[tuple[int, str]]:
    token = WEB_TOKEN
    if suffix == ".rs":
        token = RUST_TOKEN
        source = RUST_TESTS.split(source, maxsplit=1)[0]
    for match in token.finditer(source):
        groups = match.groupdict()
        text = groups["raw"] if groups["text"] is None else groups["text"]
        if text is None:
            continue
        first = source.count("\n", 0, match.start()) + 1
        for offset, line in enumerate(text.split("\n")):
            yield first + offset, PLACEHOLDER.sub("", line)
