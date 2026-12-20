"""Build and package the native application using Apple's installed tools."""
from pathlib import Path
import argparse
import plistlib
import re
import subprocess

from .bundle import package_bundle
from .icon import verified_app_icon
from .. import ROOT
from ..toolchain import macos_sdk, swift_environment, swiftpm_command

DEFAULT_VERSION = "1.0.0"
DEFAULT_BUILD_NUMBER = "2536.1.6"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--debug", action="store_true")
    parser.add_argument("--data-directory", type=Path, help="Use an isolated development database directory")
    parser.add_argument("--output", type=Path, default=ROOT / "dist" / "Cockpit Portfolio.app", help="Write the app bundle to this path")
    parser.add_argument("--version", default=DEFAULT_VERSION, help="Set the bundle version from a release tag (MAJOR.MINOR.PATCH)")
    parser.add_argument("--prebuilt", action="store_true",
                        help="Package the executable from a previous build in this checkout without running SwiftPM")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
        parser.error("--version requires MAJOR.MINOR.PATCH")
    bundle = args.output.resolve()
    if bundle.suffix != ".app":
        parser.error("--output must end in .app")
    if bundle.exists():
        try:
            existing = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
        except (OSError, ValueError):
            parser.error("--output already exists and is not a Cockpit application bundle")
        if not isinstance(existing, dict) or existing.get("CFBundleIdentifier") != "de.johannes.cockpit":
            parser.error("--output already exists and is not a Cockpit application bundle")
    configuration = "debug" if args.debug else "release"
    icon = verified_app_icon(ROOT)
    sdk = macos_sdk()
    environment = swift_environment()
    subprocess.run(["python3", str(ROOT / "tools/generate-pdf-registry.py"), "--check"], check=True)
    subprocess.run(["python3", str(ROOT / "tools/check-app-boundaries.py")], check=True)
    common = swiftpm_command("build", sdk) + ["-c", configuration]
    if not args.prebuilt:
        subprocess.run(common + ["--product", "Cockpit"], env=environment, check=True, cwd=ROOT)
    binary_directory = Path(subprocess.check_output(common + ["--show-bin-path"], env=environment, text=True, cwd=ROOT).strip().splitlines()[-1])
    if args.prebuilt and not (binary_directory / "Cockpit").is_file():
        parser.error(f"--prebuilt requires an existing {configuration} build in {binary_directory}")
    localizations = "Cockpit_AppContracts.bundle"
    files = {
        "MacOS/Cockpit": binary_directory / "Cockpit",
        "Resources/" + localizations: binary_directory / localizations,
        "Resources/Cockpit.icns": icon,
        "Resources/LICENSE": ROOT / "LICENSE",
        "Resources/NOTICE": ROOT / "NOTICE",
    }
    info = {
        "CFBundleName": "Cockpit Portfolio", "CFBundleDisplayName": "Cockpit Portfolio",
        "CFBundleIdentifier": "de.johannes.cockpit", "CFBundleExecutable": "Cockpit",
        "CFBundlePackageType": "APPL", "CFBundleShortVersionString": args.version,
        "CFBundleVersion": DEFAULT_BUILD_NUMBER if args.version == DEFAULT_VERSION else args.version,
        "CFBundleIconFile": "Cockpit.icns",
        "LSMinimumSystemVersion": "14.0", "LSApplicationCategoryType": "public.app-category.finance",
        "NSHighResolutionCapable": True, "NSPrincipalClass": "NSApplication",
        "CFBundleDocumentTypes": [{
            "CFBundleTypeName": "Cockpit database", "CFBundleTypeRole": "Editor",
            "CFBundleTypeExtensions": ["sqlite"], "LSHandlerRank": "Alternate",
        }],
        "NSHumanReadableCopyright": "Cockpit Portfolio. Includes components derived from Portfolio Performance.",
    }
    third_party = ROOT / "ThirdParty"
    if third_party.is_dir():
        files["Resources/ThirdParty"] = third_party
    if args.data_directory:
        info["CockpitDataDirectory"] = str(args.data_directory.resolve())
    rebuilt = package_bundle(bundle, files, plistlib.dumps(info), ROOT / ".local/swift/bundles")
    print(f"{'Built' if rebuilt else 'Reused'} native macOS app: {bundle}")
