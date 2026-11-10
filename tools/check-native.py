#!/usr/bin/env python3
"""Run independent native assertions without requiring the Xcode IDE."""
import argparse
import subprocess
from pathlib import Path

from native_toolchain import ROOT, macos_sdk, swift_environment, swiftpm_command

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--configuration', choices=['debug', 'release'], default='debug')
parser.add_argument('--all-products', action='store_true',
                    help='Build every package product in one SwiftPM run so build-native.py --prebuilt can reuse it')
args = parser.parse_args()
subprocess.run(["python3", str(ROOT / "tools/generate-check-registry.py"), "--check"], check=True)
subprocess.run(["python3", str(ROOT / "tools/generate-reference-catalog.py"), "--check"], check=True)
subprocess.run(["python3", str(ROOT / "tools/generate-pdf-registry.py"), "--check"], check=True)
environment = swift_environment()
if args.all_products:
    # Separate SwiftPM invocations may pick a different toolchain identifier and recompile every module.
    environment["COCKPIT_OPTIMIZED_PRODUCTS"] = "1"
    build = swiftpm_command("build", macos_sdk()) + ["-c", args.configuration]
    subprocess.run(build, env=environment, cwd=ROOT, check=True)
    binary_directory = Path(subprocess.check_output(
        build + ["--show-bin-path"], env=environment, text=True, cwd=ROOT).strip().splitlines()[-1])
    command = [str(binary_directory / "PortfolioChecks")]
else:
    command = swiftpm_command("run", macos_sdk()) + ["-c", args.configuration, "PortfolioChecks"]
raise SystemExit(subprocess.run(command, env=environment, cwd=ROOT).returncode)
