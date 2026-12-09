#!/usr/bin/env python3
from __future__ import annotations

import struct
import sys
from collections.abc import Iterator
from pathlib import Path

USAGE = "usage: strip-image-metadata.py --png FILE...\n       strip-image-metadata.py --icns FILE..."
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
BAD_PNG_CHUNKS = {b"tEXt", b"zTXt", b"iTXt", b"eXIf", b"tIME"}
KEEP_PNG_CHUNKS = {b"IHDR", b"PLTE", b"IDAT", b"IEND", b"tRNS", b"gAMA", b"cHRM", b"sRGB", b"iCCP", b"pHYs", b"sBIT"}


class Usage(Exception):
    pass


def png_chunks(data: bytes) -> Iterator[tuple[bytes, bytes]]:
    pos = len(PNG_SIGNATURE)
    while pos + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[pos : pos + 8])
        yield kind, data[pos : pos + 8 + length + 4]
        pos += 12 + length
        if kind == b"IEND":
            return


def strip_png_bytes(data: bytes) -> bytes:
    return PNG_SIGNATURE + b"".join(raw for kind, raw in png_chunks(data) if kind in KEEP_PNG_CHUNKS)


def strip_png(path: Path) -> None:
    data = path.read_bytes()
    if not data.startswith(PNG_SIGNATURE):
        raise Usage(f"not a PNG: {path}")
    path.write_bytes(strip_png_bytes(data))


def icns_entries(data: bytes) -> Iterator[tuple[bytes, bytes]]:
    pos = 8
    while pos + 8 <= len(data):
        kind, length = struct.unpack(">4sI", data[pos : pos + 8])
        if length < 8:
            return
        yield kind, data[pos + 8 : pos + length]
        pos += length


def strip_icns(path: Path) -> None:
    data = path.read_bytes()
    if not data.startswith(b"icns"):
        raise Usage(f"not an icns: {path}")
    body = b""
    for kind, payload in icns_entries(data):
        if kind == b"info":
            continue
        if payload.startswith(PNG_SIGNATURE):
            payload = strip_png_bytes(payload)
        body += kind + struct.pack(">I", len(payload) + 8) + payload
    path.write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[0] not in ("--png", "--icns"):
        print(USAGE, file=sys.stderr)
        return 2
    strip = strip_png if argv[0] == "--png" else strip_icns
    try:
        for name in argv[1:]:
            strip(Path(name))
    except Usage as e:
        print(e, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
