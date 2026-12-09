from __future__ import annotations

import os
import struct
from dataclasses import dataclass
from typing import BinaryIO

PCM_FORMATS = {(1, 8): "u8", (1, 16): "s16le", (1, 24): "s24le", (1, 32): "s32le", (3, 32): "f32le", (3, 64): "f64le"}
WAVE_FORMAT_EXTENSIBLE = 0xFFFE
UNSIZED_CHUNK = 0xFFFFFFFF
RIFF_HEADER_BYTES = 12
CHUNK_HEADER_BYTES = 8
FMT_BYTES = 16
MAX_FMT_BYTES = 40
EXTENSIBLE_SUBFORMAT = slice(24, 26)


@dataclass(frozen=True)
class WavFormat:
    channels: int
    sample_rate: int
    block: int
    pcm: str | None


@dataclass(frozen=True)
class WavData:
    channels: int
    sample_rate: int
    block: int
    pcm: str
    start: int
    bytes: int

    @property
    def duration(self) -> float:
        return self.bytes / self.block / self.sample_rate


def _format(body: bytes) -> WavFormat | None:
    if len(body) < FMT_BYTES:
        return None
    kind, channels, sample_rate, _, block, bits = struct.unpack("<HHIIHH", body[:FMT_BYTES])
    if kind == WAVE_FORMAT_EXTENSIBLE and len(body) >= EXTENSIBLE_SUBFORMAT.stop:
        kind = struct.unpack("<H", body[EXTENSIBLE_SUBFORMAT])[0]
    return WavFormat(channels, sample_rate, block, PCM_FORMATS.get((kind, bits)))


def _looks_like_chunk_id(raw: bytes) -> bool:
    return len(raw) == 4 and all(chr(b).isalnum() or b == ord(" ") for b in raw)


def _data(f: BinaryIO, fmt: WavFormat | None, *, start: int, declared: int, size: int) -> WavData | None:
    if not fmt or not fmt.pcm or fmt.sample_rate <= 0 or fmt.block <= 0:
        return None
    usable = size - start
    if 0 < declared < usable:
        f.seek(start + declared + (declared & 1))
        if _looks_like_chunk_id(f.read(4)):
            usable = declared
    usable -= usable % fmt.block
    return WavData(fmt.channels, fmt.sample_rate, fmt.block, fmt.pcm, start, usable)


def _is_wave(head: bytes) -> bool:
    return len(head) == RIFF_HEADER_BYTES and head[:4] in (b"RIFF", b"RF64") and head[8:12] == b"WAVE"


def _walk(f: BinaryIO, size: int) -> WavData | None:
    pos, fmt = RIFF_HEADER_BYTES, None
    while pos + CHUNK_HEADER_BYTES <= size:
        f.seek(pos)
        chunk_id, n = struct.unpack("<4sI", f.read(CHUNK_HEADER_BYTES))
        if chunk_id == b"data":
            return _data(f, fmt, start=pos + CHUNK_HEADER_BYTES, declared=n, size=size)
        if chunk_id == b"fmt ":
            fmt = _format(f.read(min(n, MAX_FMT_BYTES)))
            if fmt is None:
                return None
        if n == UNSIZED_CHUNK:
            return None
        pos += CHUNK_HEADER_BYTES + n + (n & 1)
    return None


def wav_in_progress(path: str) -> WavData | None:
    try:
        with open(path, "rb") as f:
            if not _is_wave(f.read(RIFF_HEADER_BYTES)):
                return None
            return _walk(f, os.fstat(f.fileno()).st_size)
    except OSError:
        return None
