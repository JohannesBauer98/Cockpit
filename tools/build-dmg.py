#!/usr/bin/env python3
"""Build a fresh, locally signed Cockpit disk image for macOS."""
from pathlib import Path
import argparse
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile


def disk_image_name(version: str, architectures: list[str]) -> str:
    """Name the image from the app metadata and the executable's actual slices."""
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("The app version must be MAJOR.MINOR.PATCH.")
    slices = set(architectures)
    if slices == {"arm64", "x86_64"}:
        architecture = "universal"
    elif slices in ({"arm64"}, {"x86_64"}):
        architecture = next(iter(slices))
    else:
        raise ValueError(f"Unsupported app architectures: {architectures}")
    return f"Cockpit-{version}-macOS-{architecture}.dmg"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, nargs="?",
                        help="Canonical disk image path (default: dist/Cockpit-VERSION-macOS-ARCH.dmg)")
    parser.add_argument("--version", help="App version from the release tag (MAJOR.MINOR.PATCH)")
    parser.add_argument("--prebuilt", action="store_true",
                        help="Package the release executable from a previous build without running SwiftPM")
    args = parser.parse_args()
    destination = args.destination.absolute() if args.destination is not None else None
    if destination is not None and (destination.suffix != ".dmg" or os.path.lexists(destination)):
        parser.error("Choose a new output path ending in .dmg.")
    output_directory = destination.parent if destination is not None else Path(__file__).resolve().parents[1] / "dist"
    output_directory.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix=".cockpit-dmg-", dir=output_directory) as temporary:
        staging = Path(temporary) / "image"
        app = staging / "Cockpit.app"
        build_command = [sys.executable, str(Path(__file__).with_name("build-native.py")), "--output", str(app)]
        if args.version is not None:
            build_command.extend(["--version", args.version])
        if args.prebuilt:
            build_command.append("--prebuilt")
        subprocess.run(build_command, check=True)

        with (app / "Contents/Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        version = info["CFBundleShortVersionString"]
        minimum_system = info["LSMinimumSystemVersion"]
        executable = app / "Contents/MacOS" / info["CFBundleExecutable"]
        architectures = subprocess.check_output(["lipo", "-archs", str(executable)], text=True).strip().split()
        if args.version is not None and version != args.version:
            parser.error(f"Built app version {version} differs from requested version {args.version}.")
        try:
            expected_name = disk_image_name(version, architectures)
        except ValueError as error:
            parser.error(str(error))
        if destination is None:
            destination = output_directory / expected_name
        elif destination.name != expected_name:
            parser.error(f"The disk image must be named {expected_name} to match the built app.")
        if os.path.lexists(destination):
            parser.error(f"The disk image already exists: {destination}")
        processors = ", ".join({"arm64": "Apple Silicon", "x86_64": "Intel"}.get(arch, arch) for arch in architectures)

        (staging / "Applications").symlink_to("/Applications", target_is_directory=True)
        shutil.copy2(Path(__file__).resolve().parents[1] / "docs/macos-first-launch.txt",
                     staging / "macOS First Launch.txt")
        (staging / "Start Here.txt").write_text(
            f"Cockpit {version} – Test Build\n"
            f"macOS {minimum_system} or later · {processors}\n\n"
            "Drag Cockpit onto Applications, then open it from that folder.\n"
            "This test build uses an ad hoc signature. "
            "It is not notarized by Apple, so macOS may block the first launch after download. "
            "Read macOS First Launch.txt for the explanation and Open Anyway instructions.\n\n"
            "Choose File → Import PP XML … to import an unencrypted Portfolio Performance XML file. "
            "The source XML stays intact.\n\n"
            "Download the matching Cockpit-Quellcode.zip from the corresponding release:\n"
            "https://github.com/JohannesBauer98/Cockpit/releases\n"
            "See Contents/Resources inside the app for LICENSE, NOTICE and third-party terms.\n",
            encoding="utf-8",
        )

        image = Path(temporary) / "Cockpit.dmg"
        subprocess.run([
            "hdiutil", "create", "-volname", f"Cockpit {version} – Test Build", "-srcfolder", str(staging),
            "-fs", "HFS+", "-format", "UDZO", str(image),
        ], check=True)
        subprocess.run(["hdiutil", "verify", str(image)], check=True)
        os.link(image, destination)

    print(f"Built disk image: {destination}")


if __name__ == "__main__":
    main()
