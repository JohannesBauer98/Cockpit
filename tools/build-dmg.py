#!/usr/bin/env python3
"""Baut ein frisches, lokal signiertes Vermögen-Testimage für macOS."""
from pathlib import Path
import argparse
import os
import plistlib
import subprocess
import sys
import tempfile


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="Pfad zur neuen DMG-Datei")
    parser.add_argument("--version", help="App-Version aus dem Release-Tag (MAJOR.MINOR.PATCH)")
    args = parser.parse_args()
    destination = args.destination.absolute()
    if destination.suffix.lower() != ".dmg" or os.path.lexists(destination):
        parser.error("Bitte einen freien Pfad mit der Endung .dmg angeben.")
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
        (staging / "Start.txt").write_text(
            f"Vermögen {version} – Testversion\n"
            f"macOS {minimum_system} oder neuer · {processors}\n\n"
            "Vermögen auf das Programme-Symbol ziehen und aus dem Ordner Programme öffnen.\n"
            "Diese Testversion ist lokal signiert und nicht von Apple notarisiert. "
            "macOS kann den ersten Start nach einem Download blockieren.\n\n"
            "Über Ablage → PP-XML importieren lässt sich eine unverschlüsselte "
            "Portfolio-Performance-Datei übernehmen. Die Quelldatei bleibt erhalten.\n\n"
            "Zum Programm gehört das separat mitgelieferte Archiv Vermoegen-Quellcode.zip (EPL-1.0). "
            "Lizenz und Herkunft stehen auch im App-Paket unter Contents/Resources.\n",
            encoding="utf-8",
        )

        image = Path(temporary) / "Vermoegen.dmg"
        subprocess.run([
            "hdiutil", "create", "-volname", f"Vermögen {version} – Testversion", "-srcfolder", str(staging),
            "-fs", "HFS+", "-format", "UDZO", str(image),
        ], check=True)
        subprocess.run(["hdiutil", "verify", str(image)], check=True)
        os.link(image, destination)

    print(f"DMG erstellt: {destination}")


if __name__ == "__main__":
    main()
