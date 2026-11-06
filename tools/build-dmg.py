#!/usr/bin/env python3
"""Build a fresh, locally signed Vermögen disk image for macOS."""
from pathlib import Path
import argparse
import os
import plistlib
import subprocess
import sys
import tempfile


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="Path for the new disk image")
    parser.add_argument("--version", help="App version from the release tag (MAJOR.MINOR.PATCH)")
    args = parser.parse_args()
    destination = args.destination.absolute()
    if destination.suffix.lower() != ".dmg" or os.path.lexists(destination):
        parser.error("Choose a new output path ending in .dmg.")
    destination.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix=".vermoegen-dmg-", dir=destination.parent) as temporary:
        staging = Path(temporary) / "image"
        app = staging / "Vermoegen.app"
        build_command = [sys.executable, str(Path(__file__).with_name("build-native.py")), "--output", str(app)]
        if args.version is not None:
            build_command.extend(["--version", args.version])
        subprocess.run(build_command, check=True)

        with (app / "Contents/Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        version = info["CFBundleShortVersionString"]
        minimum_system = info["LSMinimumSystemVersion"]
        executable = app / "Contents/MacOS" / info["CFBundleExecutable"]
        architectures = subprocess.check_output(["lipo", "-archs", str(executable)], text=True).strip().split()
        processors = ", ".join({"arm64": "Apple Silicon", "x86_64": "Intel"}.get(arch, arch) for arch in architectures)

        (staging / "Applications").symlink_to("/Applications", target_is_directory=True)
        (staging / "Start Here.txt").write_text(
            f"Vermögen {version} – Test Build\n"
            f"macOS {minimum_system} or later · {processors}\n\n"
            "Drag Vermögen onto Applications, then open it from that folder.\n"
            "This test build uses an ad hoc signature. "
            "macOS may block the first launch after download.\n\n"
            "Choose File → Import PP XML … to import an unencrypted Portfolio Performance XML file. "
            "The source XML stays intact.\n\n"
            "The matching source archive is Vermoegen-Quellcode.zip (EPL-1.0). "
            "See Contents/Resources inside the app for license and attribution files.\n",
            encoding="utf-8",
        )

        image = Path(temporary) / "Vermoegen.dmg"
        subprocess.run([
            "hdiutil", "create", "-volname", f"Vermögen {version} – Test Build", "-srcfolder", str(staging),
            "-fs", "HFS+", "-format", "UDZO", str(image),
        ], check=True)
        subprocess.run(["hdiutil", "verify", str(image)], check=True)
        os.link(image, destination)

    print(f"Built disk image: {destination}")


if __name__ == "__main__":
    main()
