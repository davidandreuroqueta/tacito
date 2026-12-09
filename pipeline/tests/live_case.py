import array
import json
import math
import struct


def wav_recording(path, seconds, *, sr=48000, freq=440.0, closed=False):
    samples = array.array("h", (int(8000 * math.sin(2 * math.pi * freq * i / sr)) for i in range(int(seconds * sr))))
    data = samples.tobytes()
    fmt = struct.pack("<HHIIHH", 1, 1, sr, sr * 2, 2, 16)
    body = (
        b"WAVE"
        + b"JUNK"
        + struct.pack("<I", 28)
        + bytes(28)
        + b"fmt "
        + struct.pack("<I", 16)
        + fmt
        + b"FLLR"
        + struct.pack("<I", 100)
        + bytes(100)
        + b"data"
        + struct.pack("<I", len(data) if closed else 0)
    )
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", len(body) + len(data) if closed else 0) + body + data)


def append_audio(path, seconds, sr=48000):
    with open(path, "ab") as f:
        f.write(array.array("h", [3000, -3000] * int(seconds * sr / 2)).tobytes())


def read_file(path, as_json=False, binary=False):
    with open(path, "rb" if binary else "r", **({} if binary else {"encoding": "utf-8"})) as f:
        return json.load(f) if as_json else f.read()
