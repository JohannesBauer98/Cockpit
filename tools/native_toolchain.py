"""Shared Swift toolchain for the app, checks, and CLI."""
import argparse
from pathlib import Path
import hashlib
import os
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".local" / "swift"


def sdk_path(sdk: str) -> Path:
    return Path(subprocess.check_output(["xcrun", "--sdk", sdk, "--show-sdk-path"], text=True).strip())


def macos_sdk() -> Path:
    return sdk_path("macosx")


def swiftpm_command(action: str, sdk: Path) -> list[str]:
    return [
        "swift", action, "--disable-sandbox", "--sdk", str(sdk),
        "--package-path", str(ROOT / "native"),
        "--scratch-path", str(CACHE / "build"),
        "--cache-path", str(CACHE / "cache"),
        "--config-path", str(CACHE / "config"),
        "--security-path", str(CACHE / "security"),
    ]


def swift_environment() -> dict[str, str]:
    return dict(
        os.environ,
        CLANG_MODULE_CACHE_PATH=str(CACHE / "clang"),
        SWIFTPM_MODULECACHE_OVERRIDE=str(CACHE / "modules"),
    )


def cache_fingerprint(sdk_name: str = "macosx") -> str:
    """Separate build caches across actual runner images, compilers and SDKs."""
    sdk = (macos_sdk() if sdk_name == "macosx" else sdk_path(sdk_name)).resolve()
    parts = [sdk_name, str(sdk), str(ROOT.resolve())]
    settings = sdk / 'SDKSettings.json'
    if not settings.is_file():
        settings = sdk / 'SDKSettings.plist'
    # Fingerprint the selected SDK even if xcrun points at a different Xcode.
    parts.append(hashlib.sha256(settings.read_bytes()).hexdigest())
    compiler = ["swift", "--version"] if sdk_name == "macosx" else ["xcrun", "swift", "--version"]
    commands = [compiler, ["sw_vers", "-buildVersion"]]
    if sdk_name != "macosx":
        commands.append(["xcodebuild", "-version"])
    for command in commands:
        parts.append(subprocess.check_output(command, text=True).strip())
    return hashlib.sha256("\n".join(parts).encode()).hexdigest()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk", choices=("macosx", "iphonesimulator", "iphoneos"), default="macosx")
    print(cache_fingerprint(parser.parse_args().sdk))
