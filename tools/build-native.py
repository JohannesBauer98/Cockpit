#!/usr/bin/env python3
"""Build and package the native application using Apple's installed tools."""
from pathlib import Path
import argparse
import plistlib
import re
import shutil
import struct
import subprocess

from native_toolchain import CACHE, ROOT, macos_sdk, swift_environment, swiftpm_command

parser = argparse.ArgumentParser()
parser.add_argument("--debug", action="store_true")
parser.add_argument("--data-directory", type=Path, help="Use an isolated development database directory")
parser.add_argument("--output", type=Path, default=ROOT / "dist" / "Vermoegen.app", help="Write the app bundle to this path")
parser.add_argument("--version", help="Set the bundle version from a release tag (MAJOR.MINOR.PATCH)")
args = parser.parse_args()
if args.version is not None and not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
    parser.error("--version requires MAJOR.MINOR.PATCH")
configuration = "debug" if args.debug else "release"
sdk = macos_sdk()
environment = swift_environment()
common = swiftpm_command("build", sdk) + ["-c", configuration]
subprocess.run(common + ["--product", "Vermoegen"], env=environment, check=True, cwd=ROOT)
binary_directory = Path(subprocess.check_output(common + ["--show-bin-path"], env=environment, text=True, cwd=ROOT).strip().splitlines()[-1])
bundle = args.output.resolve()
contents = bundle / "Contents"
(contents / "MacOS").mkdir(parents=True, exist_ok=True)
(contents / "Resources").mkdir(parents=True, exist_ok=True)
shutil.copy2(binary_directory / "Vermoegen", contents / "MacOS" / "Vermoegen")
localizations = "Vermoegen_VermoegenApp.bundle"
shutil.copytree(
    binary_directory / localizations, contents / "Resources" / localizations, dirs_exist_ok=True)
iconset = CACHE / "Vermoegen.iconset"
icon = CACHE / "Vermoegen.icns"
subprocess.run(["swift", "-sdk", str(sdk), str(ROOT / "tools/icon.swift"), str(iconset)], env=environment, check=True)
# ICNS is a container of the already-rendered PNG representations. Encoding it
# directly also works on CLT versions whose iconutil rejects valid iconsets.
representations = [(b"icp4", "16x16"), (b"icp5", "32x32"), (b"ic07", "128x128"), (b"ic08", "256x256"), (b"ic09", "512x512"), (b"ic10", "512x512@2x"), (b"ic11", "16x16@2x"), (b"ic12", "32x32@2x"), (b"ic13", "128x128@2x"), (b"ic14", "256x256@2x")]
chunks = []
for kind, name in representations:
    png = (iconset / f"icon_{name}.png").read_bytes()
    chunks.append(struct.pack(">4sI", kind, len(png) + 8) + png)
payload = b"".join(chunks)
icon.write_bytes(struct.pack(">4sI", b"icns", len(payload) + 8) + payload)
shutil.copy2(icon, contents / "Resources" / "Vermoegen.icns")
info = {
    "CFBundleName": "Vermögen", "CFBundleDisplayName": "Vermögen",
    "CFBundleIdentifier": "de.johannes.vermoegen", "CFBundleExecutable": "Vermoegen",
    "CFBundlePackageType": "APPL", "CFBundleShortVersionString": args.version or "0.2.1",
    "CFBundleVersion": args.version or "3",
    "CFBundleIconFile": "Vermoegen.icns",
    "LSMinimumSystemVersion": "14.0", "LSApplicationCategoryType": "public.app-category.finance",
    "NSHighResolutionCapable": True, "NSPrincipalClass": "NSApplication",
    "CFBundleDocumentTypes": [{
        "CFBundleTypeName": "Vermögen-Datenbank", "CFBundleTypeRole": "Editor",
        "CFBundleTypeExtensions": ["sqlite"], "LSHandlerRank": "Alternate",
    }],
    "NSHumanReadableCopyright": "Vermögen – lokales Portfolio. Enthält unter EPL-1.0 abgeleitete Portfolio-Performance-Komponenten.",
}
for notice in ["LICENSE", "NOTICE"]:
    shutil.copy2(ROOT / notice, contents / "Resources" / notice)
third_party = ROOT / "native" / "ThirdParty"
if third_party.is_dir():
    shutil.copytree(third_party, contents / "Resources" / "ThirdParty", dirs_exist_ok=True)
if args.data_directory:
    info["VermoegenDataDirectory"] = str(args.data_directory.resolve())
with (contents / "Info.plist").open("wb") as handle:
    plistlib.dump(info, handle)
subprocess.run(["codesign", "--force", "--sign", "-", str(bundle)], check=True)
subprocess.run(["codesign", "--verify", "--strict", str(bundle)], check=True)
print(f"Native Mac-App erstellt: {bundle}")
