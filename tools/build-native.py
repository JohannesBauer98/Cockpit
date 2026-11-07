#!/usr/bin/env python3
"""Build and package the native application using Apple's installed tools."""
from pathlib import Path
import argparse
import plistlib
import re
import shutil
import subprocess

from native_icon import verified_app_icon
from native_toolchain import ROOT, macos_sdk, swift_environment, swiftpm_command

DEFAULT_VERSION = "0.3.0"
DEFAULT_BUILD_NUMBER = "4"

parser = argparse.ArgumentParser()
parser.add_argument("--debug", action="store_true")
parser.add_argument("--data-directory", type=Path, help="Use an isolated development database directory")
parser.add_argument("--output", type=Path, default=ROOT / "dist" / "Vermoegen.app", help="Write the app bundle to this path")
parser.add_argument("--version", default=DEFAULT_VERSION, help="Set the bundle version from a release tag (MAJOR.MINOR.PATCH)")
args = parser.parse_args()
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
    parser.error("--version requires MAJOR.MINOR.PATCH")
configuration = "debug" if args.debug else "release"
icon = verified_app_icon(ROOT)
sdk = macos_sdk()
environment = swift_environment()
subprocess.run(["python3", str(ROOT / "tools/generate-pdf-registry.py"), "--check"], check=True)
subprocess.run(["python3", str(ROOT / "tools/check-app-boundaries.py")], check=True)
common = swiftpm_command("build", sdk) + ["-c", configuration]
subprocess.run(common + ["--product", "Vermoegen"], env=environment, check=True, cwd=ROOT)
binary_directory = Path(subprocess.check_output(common + ["--show-bin-path"], env=environment, text=True, cwd=ROOT).strip().splitlines()[-1])
bundle = args.output.resolve()
contents = bundle / "Contents"
(contents / "MacOS").mkdir(parents=True, exist_ok=True)
(contents / "Resources").mkdir(parents=True, exist_ok=True)
shutil.copy2(binary_directory / "Vermoegen", contents / "MacOS" / "Vermoegen")
# Remove the superseded resource target when updating an existing output bundle.
legacy_localizations = contents / "Resources" / "Vermoegen_VermoegenApp.bundle"
if legacy_localizations.is_dir():
    shutil.rmtree(legacy_localizations)
localizations = "Vermoegen_AppContracts.bundle"
shutil.copytree(
    binary_directory / localizations, contents / "Resources" / localizations, dirs_exist_ok=True)
shutil.copy2(icon, contents / "Resources" / "Vermoegen.icns")
info = {
    "CFBundleName": "Vermögen", "CFBundleDisplayName": "Vermögen",
    "CFBundleIdentifier": "de.johannes.vermoegen", "CFBundleExecutable": "Vermoegen",
    "CFBundlePackageType": "APPL", "CFBundleShortVersionString": args.version,
    "CFBundleVersion": DEFAULT_BUILD_NUMBER if args.version == DEFAULT_VERSION else args.version,
    "CFBundleIconFile": "Vermoegen.icns",
    "LSMinimumSystemVersion": "14.0", "LSApplicationCategoryType": "public.app-category.finance",
    "NSHighResolutionCapable": True, "NSPrincipalClass": "NSApplication",
    "CFBundleDocumentTypes": [{
        "CFBundleTypeName": "Vermögen database", "CFBundleTypeRole": "Editor",
        "CFBundleTypeExtensions": ["sqlite"], "LSHandlerRank": "Alternate",
    }],
    "NSHumanReadableCopyright": "Vermögen includes components derived from Portfolio Performance under EPL-1.0.",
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
print(f"Built native macOS app: {bundle}")
