#!/usr/bin/env python3
"""Run a native developer executable with the same SDK and caches as the app."""
from pathlib import Path
import os
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
cache = root / ".local" / "swift"
sdk = Path("/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
if not sdk.exists():
    sdk = Path(subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip())
if len(sys.argv) < 2 or sys.argv[1] not in {"PortfolioCLI", "PortfolioChecks"}:
    raise SystemExit("Aufruf: python3 tools/run-native.py PortfolioCLI <Befehl> [Argumente]")
environment = dict(os.environ, CLANG_MODULE_CACHE_PATH=str(cache / "clang"), SWIFTPM_MODULECACHE_OVERRIDE=str(cache / "modules"))
command = ["swift", "run", "--disable-sandbox", "--sdk", str(sdk), "--package-path", str(root / "native"), "--scratch-path", str(cache / "build"), "--cache-path", str(cache / "cache"), "--config-path", str(cache / "config"), "--security-path", str(cache / "security")]
raise SystemExit(subprocess.run(command + sys.argv[1:], env=environment, cwd=root).returncode)
