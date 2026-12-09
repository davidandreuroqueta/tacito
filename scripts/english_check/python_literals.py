from __future__ import annotations

import ast
import io
import re
import tokenize
from collections.abc import Iterator

STRING = re.compile(r'(#+)".*?"\1|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'')
PY_STRING_TOKENS = {
    tokenize.STRING,
    *(getattr(tokenize, name) for name in ("FSTRING_MIDDLE", "TSTRING_MIDDLE") if hasattr(tokenize, name)),
}


def python_literals(source: str) -> Iterator[tuple[int, str]]:
    try:
        tokens = list(tokenize.generate_tokens(io.StringIO(source).readline))
    except (tokenize.TokenError, SyntaxError):
        for number, line in enumerate(source.splitlines(), 1):
            for match in STRING.finditer(line):
                yield number, match.group()
        return
    for token in tokens:
        if token.type in PY_STRING_TOKENS:
            for offset, line in enumerate(python_string_value(token).split("\n")):
                yield token.start[0] + offset, line


def python_string_value(token: tokenize.TokenInfo) -> str:
    if token.type == tokenize.STRING:
        try:
            value = ast.literal_eval(token.string)
        except (ValueError, SyntaxError):
            return token.string
        return value if isinstance(value, str) else ""
    return token.string
