"""Shared Swift toolchain for the app, checks, and CLI."""
from pathlib import Path
import hashlib
import os
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".local" / "swift"


def macos_sdk() -> Path:
    sdk = Path("/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
    if sdk.is_dir():
        return sdk
    return Path(subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip())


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


def cache_fingerprint() -> str:
    """Separate build caches across actual runner images, compilers and SDKs."""
    sdk = macos_sdk().resolve()
    parts = [str(sdk), str(ROOT.resolve())]
    settings = sdk / 'SDKSettings.json'
    if not settings.is_file():
        settings = sdk / 'SDKSettings.plist'
    # The selected SDK can come from Command Line Tools while xcrun uses Xcode.
    parts.append(hashlib.sha256(settings.read_bytes()).hexdigest())
    for command in (["swift", "--version"], ["sw_vers", "-buildVersion"]):
        parts.append(subprocess.check_output(command, text=True).strip())
    return hashlib.sha256("\n".join(parts).encode()).hexdigest()


if __name__ == '__main__':
    print(cache_fingerprint())
