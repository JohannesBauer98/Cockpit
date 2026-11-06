"""Gemeinsame Swift-Toolchain für App, Prüfungen und CLI."""
from pathlib import Path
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
