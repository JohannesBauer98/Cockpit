"""Regenerate and validate the pre-rendered application icon."""
from pathlib import Path
import hashlib
import json
import shutil
import struct
import subprocess
import tempfile

from native_toolchain import CACHE, ROOT, macos_sdk, swift_environment

ICON_PATH = Path("native/macOS/Resources/Cockpit.icns")
METADATA_PATH = ICON_PATH.with_suffix(".icns.json")
INPUTS = {
    "renderer": Path("tools/icon.swift"),
    "generator": Path("tools/native_icon.py"),
    "icon": ICON_PATH,
}
REPRESENTATIONS = [
    (b"icp4", "16x16"), (b"icp5", "32x32"), (b"ic07", "128x128"),
    (b"ic08", "256x256"), (b"ic09", "512x512"), (b"ic10", "512x512@2x"),
    (b"ic11", "16x16@2x"), (b"ic12", "32x32@2x"),
    (b"ic13", "128x128@2x"), (b"ic14", "256x256@2x"),
]


def fingerprints(root: Path) -> dict[str, str]:
    return {name: hashlib.sha256((root / path).read_bytes()).hexdigest()
            for name, path in INPUTS.items()}


def verified_app_icon(root: Path) -> Path:
    try:
        recorded = json.loads((root / METADATA_PATH).read_text())
        if recorded == fingerprints(root):
            return root / ICON_PATH
    except (OSError, ValueError):
        pass
    raise SystemExit(
        "The application icon is missing or stale. Run python3 tools/native_icon.py "
        "and commit the updated files under native/macOS/Resources/."
    )


def main() -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="icon-", dir=CACHE) as temporary:
        iconset = Path(temporary) / "Cockpit.iconset"
        subprocess.run([
            "swift", "-sdk", str(macos_sdk()), str(ROOT / "tools/icon.swift"), str(iconset)
        ], env=swift_environment(), check=True, cwd=ROOT)
        # Encode the ICNS container directly, including on CLT versions whose
        # iconutil rejects otherwise valid PNG iconsets.
        chunks = []
        for kind, name in REPRESENTATIONS:
            png = (iconset / f"icon_{name}.png").read_bytes()
            chunks.append(struct.pack(">4sI", kind, len(png) + 8) + png)
        payload = b"".join(chunks)
        generated = Path(temporary) / "Cockpit.icns"
        generated.write_bytes(struct.pack(">4sI", b"icns", len(payload) + 8) + payload)
        destination = ROOT / ICON_PATH
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(generated, destination)
    (ROOT / METADATA_PATH).write_text(json.dumps(fingerprints(ROOT), indent=2) + "\n")
    print(f"Generated application icon: {verified_app_icon(ROOT)}")


if __name__ == "__main__":
    main()
