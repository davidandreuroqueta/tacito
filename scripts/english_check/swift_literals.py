from __future__ import annotations

import re
from dataclasses import dataclass

SWIFT_OPENING = re.compile(r'(#*)("""|")')


@dataclass
class StringFrame:
    hashes: int
    closing: str


@dataclass
class CodeFrame:
    depth: int = 0


class SwiftLexer:
    def __init__(self, source: str) -> None:
        self.source = source
        self.position = 0
        self.line = 1
        self.frames: list[StringFrame | CodeFrame] = []
        self.text: list[str] = []
        self.text_line = 1
        self.found: list[tuple[int, str]] = []

    def advance(self, count: int) -> None:
        self.line += self.source.count("\n", self.position, self.position + count)
        self.position += count

    def flush(self) -> None:
        for offset, part in enumerate("".join(self.text).split("\n")):
            if part:
                self.found.append((self.text_line + offset, part))
        self.text.clear()

    def string_step(self, frame: StringFrame) -> None:
        source, at = self.source, self.position
        escape = "\\" + "#" * frame.hashes
        if source.startswith(escape + "(", at):
            self.flush()
            self.frames.append(CodeFrame())
            self.advance(len(escape) + 1)
        elif source.startswith(escape, at):
            self.text.append(source[at : at + len(escape) + 1])
            self.advance(len(escape) + 1)
        elif source.startswith(frame.closing, at):
            self.flush()
            self.frames.pop()
            self.advance(len(frame.closing))
        else:
            self.text.append(source[at])
            self.advance(1)

    def block_comment_end(self, at: int) -> int:
        depth, end = 1, at + 2
        while end < len(self.source) and depth:
            if self.source.startswith("/*", end):
                depth, end = depth + 1, end + 2
            elif self.source.startswith("*/", end):
                depth, end = depth - 1, end + 2
            else:
                end += 1
        return end

    def parenthesis(self, char: str) -> None:
        frame = self.frames[-1]
        if not isinstance(frame, CodeFrame):
            return
        if char == "(":
            frame.depth += 1
        elif frame.depth:
            frame.depth -= 1
        else:
            self.frames.pop()
            self.text_line = self.line

    def code_step(self) -> None:
        source, at = self.source, self.position
        if source.startswith("//", at):
            end = source.find("\n", at)
            self.advance((len(source) if end < 0 else end) - at)
        elif source.startswith("/*", at):
            self.advance(self.block_comment_end(at) - at)
        elif opening := SWIFT_OPENING.match(source, at):
            hashes = len(opening.group(1))
            self.frames.append(StringFrame(hashes, opening.group(2) + "#" * hashes))
            self.advance(opening.end() - at)
            self.text_line = self.line
        else:
            if self.frames and source[at] in "()":
                self.parenthesis(source[at])
            self.advance(1)

    def run(self) -> list[tuple[int, str]]:
        while self.position < len(self.source):
            frame = self.frames[-1] if self.frames else None
            if isinstance(frame, StringFrame):
                self.string_step(frame)
            else:
                self.code_step()
        self.flush()
        return self.found


def swift_literals(source: str) -> list[tuple[int, str]]:
    return SwiftLexer(source).run()
