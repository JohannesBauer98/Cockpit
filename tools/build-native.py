#!/usr/bin/env python3
"""Build and package the native application using Apple's installed tools."""
from pathlib import Path
import argparse
import os
import plistlib
import shutil
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--debug", action="store_true")
parser.add_argument("--data-directory", type=Path, help="Use an isolated development database directory")
args = parser.parse_args()
configuration = "debug" if args.debug else "release"
sdk = Path("/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
if not sdk.exists():
    sdk = Path(subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip())
cache = ROOT / ".local" / "swift"
environment = dict(os.environ, CLANG_MODULE_CACHE_PATH=str(cache / "clang"), SWIFTPM_MODULECACHE_OVERRIDE=str(cache / "modules"))
common = ["swift", "build", "--disable-sandbox", "--sdk", str(sdk), "--package-path", str(ROOT / "native"), "--scratch-path", str(cache / "build"), "--cache-path", str(cache / "cache"), "--config-path", str(cache / "config"), "--security-path", str(cache / "security"), "-c", configuration]
subprocess.run(common + ["--product", "Vermoegen"], env=environment, check=True, cwd=ROOT)
binary_directory = Path(subprocess.check_output(common + ["--show-bin-path"], env=environment, text=True, cwd=ROOT).strip().splitlines()[-1])
bundle = ROOT / "dist" / "Vermoegen.app"
contents = bundle / "Contents"
(contents / "MacOS").mkdir(parents=True, exist_ok=True)
(contents / "Resources").mkdir(parents=True, exist_ok=True)
shutil.copy2(binary_directory / "Vermoegen", contents / "MacOS" / "Vermoegen")
iconset = cache / "Vermoegen.iconset"
icon = cache / "Vermoegen.icns"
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
    "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "0.2.0", "CFBundleVersion": "2",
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
