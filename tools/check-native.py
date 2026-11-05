#!/usr/bin/env python3
"""Run independent native assertions without requiring the Xcode IDE."""
from pathlib import Path
import os
import subprocess

root = Path(__file__).resolve().parents[1]
cache = root / ".local" / "swift"
sdk = Path("/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
if not sdk.exists():
    sdk = Path(subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip())
environment = dict(os.environ, CLANG_MODULE_CACHE_PATH=str(cache / "clang"), SWIFTPM_MODULECACHE_OVERRIDE=str(cache / "modules"))
subprocess.run(["swift", "run", "--disable-sandbox", "--sdk", str(sdk), "--package-path", str(root / "native"), "--scratch-path", str(cache / "build"), "--cache-path", str(cache / "cache"), "--config-path", str(cache / "config"), "--security-path", str(cache / "security"), "PortfolioChecks"], env=environment, check=True, cwd=root)
