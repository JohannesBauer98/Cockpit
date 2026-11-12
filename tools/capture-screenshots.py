#!/usr/bin/env python3
"""Capture deterministic public-fixture scenes from a real signed macOS app."""
import argparse
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zlib

from ci_scope import path_platforms, platform_policy

ROOT = Path(__file__).resolve().parents[1]
AUTO_SCENE_LIMIT = 12
SCENE_PRIORITY = ('launch', 'overview', 'dashboard', 'allocation', 'payments-matrix', 'securities',
                  'security-detail', 'transactions', 'portfolio-detail', 'group-editor',
                  'booking-sale', 'pdf-import-review')


def select_scenes(body, changed_files, mapping):
    selected = {("launch", "de"), ("launch", "en")}
    blocks = re.findall(r"<!--\s*factory:screenshots\s+(.*?)-->", body, re.S)
    if len(blocks) > 1:
        raise ValueError("Use only one factory:screenshots block")
    if blocks:
        tokens = blocks[0].split()
    else:
        tokens = {scene for pattern, scenes in mapping.items()
                  if any(fnmatch.fnmatchcase(path, pattern) for path in changed_files) for scene in scenes}
        ids = {token.partition('@')[0] for token in tokens} | {'launch'}
        priority = {scene: index for index, scene in enumerate(SCENE_PRIORITY)}
        sampled = set(sorted(ids, key=lambda scene: (priority.get(scene, len(priority)), scene))[:AUTO_SCENE_LIMIT])
        tokens = [token for token in tokens if token.partition('@')[0] in sampled]
    for token in tokens:
        match = re.fullmatch(r"([a-z][a-z-]*)(?:@(de|en))?", token)
        if not match:
            raise ValueError(f"Invalid screenshot scene: {token}")
        scene, language = match.groups()
        selected.update((scene, lang) for lang in ([language] if language else ["de", "en"]))
    return sorted(selected)


def capture_plan(body, changed_files, mapping):
    policy = platform_policy(ROOT)
    mac_paths = [path for path in changed_files if 'macos' in path_platforms(path, policy)]
    if changed_files and not mac_paths:
        return {'required': False, 'selection': []}
    selection = select_scenes(body, mac_paths, mapping)
    # Decide before allocating a Mac. Unknown/root paths retain launch coverage.
    visual = ['src/Shared/**', 'src/macOS/**', 'src/iOS/**', 'src/CLI/**', 'tests/Support/**', 'ThirdParty/**',
              'Package.swift', 'src/reference/**', 'tools/capture-screenshots.py',
              'tools/build-native.py', 'tools/native_toolchain.py', 'tools/native_bundle.py', 'tools/native_icon.py',
              'tools/icon.swift', '.github/factory/scene-map.yml']
    nonvisual = ['docs/**', 'tools/**', 'factory/**', '.github/**', 'README.md']
    tests = ['tests/Checks/**', 'tests/Unit/**', 'tests/macOS/ViewChecks/**']
    # A Mac request cannot allocate a Mac for an otherwise phone-only diff.
    explicit = len(mac_paths) == len(changed_files) and re.search(r'<!--\s*factory:screenshots\s+', body)
    required = bool(explicit) or not changed_files
    for path in mac_paths:
        if any(fnmatch.fnmatchcase(path, pattern) for pattern in tests):
            continue
        required = required or any(fnmatch.fnmatchcase(path, pattern) for pattern in [*visual, *mapping])
        required = required or not any(fnmatch.fnmatchcase(path, pattern) for pattern in nonvisual)
    return {'required': required, 'selection': selection}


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


def has_scene_entrypoint(project):
    # The base of a layout migration can still have the original source path.
    return any((project / folder / "ScreenshotScenes.swift").is_file() for folder in (
        "src/macOS/CockpitApp", "macOS/CockpitApp", "native/macOS/CockpitApp", "native/Sources/CockpitApp",
    ))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=ROOT / "dist/Cockpit.app")
    parser.add_argument("--output", type=Path, default=ROOT / "dist/screenshots")
    parser.add_argument("--phase", choices=["before", "after"], default="after")
    parser.add_argument("--body-file", type=Path)
    parser.add_argument("--changed-files", nargs="*", default=[])
    parser.add_argument("--selection", type=Path, help="Reuse the head's scene/language selection for the base")
    parser.add_argument("--allow-missing-scenes", action="store_true")
    parser.add_argument("--project-root", type=Path, default=ROOT, help="Fixture/workspace of the app being captured")
    parser.add_argument("--plan", action="store_true", help="Print capture requirements without building or launching the app")
    parser.add_argument("--can-capture", action="store_true", help="Check whether the project has a scene entry point")
    args = parser.parse_args()
    if args.can_capture:
        return 0 if has_scene_entrypoint(args.project_root) else 1
    executable = args.app.resolve() / "Contents/MacOS/Cockpit"
    body = args.body_file.read_text() if args.body_file else ""
    mapping = json.loads((ROOT / ".github/factory/scene-map.yml").read_text())
    if args.plan:
        print(json.dumps(capture_plan(body, args.changed_files, mapping)))
        return
    selection = (json.loads(args.selection.read_text())["selection"] if args.selection
                 else capture_plan(body, args.changed_files, mapping)["selection"])
    args.output.mkdir(parents=True, exist_ok=True)
    environment = {**os.environ, "TZ": "UTC", "COCKPIT_DATA_DIR": str(ROOT / ".local/ci/screenshots")}
    project = args.project_root.resolve()
    result = subprocess.run([str(executable), "--list-screenshot-scenes"], env=environment,
                            capture_output=True, text=True, timeout=15, cwd=project) if has_scene_entrypoint(project) else None
    if result is not None:
        result.check_returncode()
    # Older merge bases have no screenshot entry point. Do not launch their normal app.
    available = json.loads(result.stdout) if result and result.returncode == 0 else []
    manifest = {"schema": 1, "phase": args.phase, "selection": selection, "images": [], "unavailable": []}
    for scene, language in selection:
        if scene not in available:
            if args.phase != "before" or not args.allow_missing_scenes:
                raise ValueError(f"Unknown scene: {scene}")
            manifest["unavailable"].append({"scene": scene, "language": language, "reason": "Scene absent from merge base"})
            continue
        scratch = ROOT / ".local/ci"
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=scratch, prefix="shot-") as temporary:
            subprocess.run([str(executable), "--screenshot-scene", scene, "--language", language,
                            "--database", str(Path(temporary) / "fixture.sqlite"),
                            "--output", str(args.output.resolve())], cwd=project, env=environment, check=True, timeout=45)
        path = args.output / f"{scene}@{language}.png"
        data = path.read_bytes()
        width, height, pixel_hash = png_info(data)
        manifest["images"].append({"scene": scene, "language": language, "phase": args.phase,
                                   "file": path.name, "size": [width, height], "sha256": hashlib.sha256(data).hexdigest(),
                                   "pixel_sha256": pixel_hash})
        print(f"{args.phase}: {scene}@{language} {width}x{height}", flush=True)
    (args.output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    raise SystemExit(main())
