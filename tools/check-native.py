#!/usr/bin/env python3
"""Run independent native assertions without requiring the Xcode IDE."""
import argparse
import subprocess

from native_toolchain import ROOT, macos_sdk, swift_environment, swiftpm_command

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--configuration', choices=['debug', 'release'], default='debug')
args = parser.parse_args()
subprocess.run(["python3", str(ROOT / "tools/generate-check-registry.py"), "--check"], check=True)
subprocess.run(["python3", str(ROOT / "tools/generate-reference-catalog.py"), "--check"], check=True)
subprocess.run(["python3", str(ROOT / "tools/generate-pdf-registry.py"), "--check"], check=True)
command = swiftpm_command("run", macos_sdk()) + ["-c", args.configuration, "PortfolioChecks"]
raise SystemExit(subprocess.run(command, env=swift_environment(), cwd=ROOT).returncode)
