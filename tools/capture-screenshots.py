#!/usr/bin/env python3
"""Capture deterministic public-fixture scenes from a real signed macOS app."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zlib

ROOT = Path(__file__).resolve().parents[1]


def png_info(data):
    """Decode PNG scanlines, rejecting truncated, empty and uniform captures (no Pillow)."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("Invalid PNG signature")
    position, compressed, header = 8, bytearray(), None
    ended = False
    while position + 12 <= len(data):
        length, kind = struct.unpack(">I4s", data[position:position + 8])
        payload = data[position + 8:position + 8 + length]
        crc = data[position + 8 + length:position + 12 + length]
        if len(crc) != 4 or zlib.crc32(kind + payload) != struct.unpack(">I", crc)[0]:
            raise ValueError("Invalid PNG checksum")
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", payload)
        elif kind == b"IDAT":
            compressed.extend(payload)
        elif kind == b"IEND":
            ended = True
            break
        position += length + 12
    if not header or not ended:
        raise ValueError("Incomplete PNG")
    width, height, bits, color, compression, filtering, interlace = header
    if not (800 <= width <= 6000 and 500 <= height <= 4000) or bits != 8 or color not in (2, 6) or any((compression, filtering, interlace)):
        raise ValueError("Unexpected PNG dimensions or encoding")
    channels = 4 if color == 6 else 3
    stride = width * channels
    decoder = zlib.decompressobj()
    raw = decoder.decompress(compressed, (stride + 1) * height + 1)
    if len(raw) != (stride + 1) * height or not decoder.eof:
        raise ValueError("Truncated or oversized PNG pixels")
    previous = bytearray(stride)
    colors = set()
    pixels = hashlib.sha256(struct.pack(">IIB", width, height, channels))
    for row_index in range(height):
        start = row_index * (stride + 1)
        kind = raw[start]
        row = bytearray(raw[start + 1:start + 1 + stride])
        if kind not in range(5):
            raise ValueError("Invalid PNG filter")
        for i in range(stride):
            a = row[i - channels] if i >= channels else 0
            b = previous[i]
            c = previous[i - channels] if i >= channels else 0
            if kind == 1:
                row[i] = (row[i] + a) & 255
            elif kind == 2:
                row[i] = (row[i] + b) & 255
            elif kind == 3:
                row[i] = (row[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                distances = [abs(p - a), abs(p - b), abs(p - c)]
                row[i] = (row[i] + [a, b, c][distances.index(min(distances))]) & 255
        # Sample a grid, so a single stray pixel cannot make a blank image pass.
        if row_index % 8 == 0 and len(colors) < 32:
            colors.update(bytes(row[i:i + 3]) for i in range(0, stride, channels * 8)
                          if channels == 3 or row[i + 3] > 0)
        pixels.update(row)
        previous = row
    if len(colors) < 16:
        raise ValueError("Empty or uniform screenshot")
    return width, height, pixels.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=ROOT / ".local/dev/Cockpit.app")
    parser.add_argument("--output", type=Path, default=ROOT / "dist/screenshots")
    parser.add_argument("--scene", action="append", help="Capture a named scene (default: launch)")
    parser.add_argument("--language", action="append", choices=["de", "en"])
    parser.add_argument("--list-scenes", action="store_true", help="List the scenes supported by the built app")
    args = parser.parse_args()
    scenes = list(dict.fromkeys(args.scene or ["launch"]))
    languages = list(dict.fromkeys(args.language or ["de", "en"]))
    if not all(re.fullmatch(r"[a-z][a-z-]*", scene) for scene in scenes):
        parser.error("Choose valid scene IDs.")
    executable = args.app.resolve() / "Contents/MacOS/Cockpit"
    output = args.output.resolve()
    scratch = ROOT / ".local"
    scratch.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch, prefix="screenshots.") as temporary:
        workspace = Path(temporary)
        environment = {**os.environ, "TZ": "UTC", "COCKPIT_DATA_DIR": str(workspace)}
        available = json.loads(subprocess.check_output(
            [str(executable), "--list-screenshot-scenes"], cwd=ROOT, env=environment, text=True, timeout=15))
        if args.list_scenes:
            print("\n".join(available))
            return
        if unknown := set(scenes) - set(available):
            parser.error("Unknown scenes: " + ", ".join(sorted(unknown)))
        output.mkdir(parents=True, exist_ok=True)
        images = []
        for scene in scenes:
            for language in languages:
                with tempfile.TemporaryDirectory(dir=workspace) as capture:
                    folder = Path(capture)
                    subprocess.run([str(executable), "--screenshot-scene", scene, "--language", language,
                                    "--database", str(folder / "fixture.sqlite"), "--output", str(folder)],
                                   cwd=ROOT, env=environment, check=True, timeout=45)
                    name = f"{scene}@{language}.png"
                    data = (folder / name).read_bytes()
                    width, height, pixel_hash = png_info(data)
                    (output / name).write_bytes(data)
                images.append({"scene": scene, "language": language, "file": name, "size": [width, height],
                               "sha256": hashlib.sha256(data).hexdigest(), "pixel_sha256": pixel_hash})
                print(f"{name} {width}x{height}", flush=True)
    (output / "manifest.json").write_text(json.dumps({"schema": 1, "images": images}, indent=2) + "\n")


if __name__ == "__main__":
    main()
