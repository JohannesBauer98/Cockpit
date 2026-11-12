"""Run a native developer executable with the same SDK and caches as the app."""
import subprocess
import sys

from .. import ROOT
from ..toolchain import macos_sdk, swift_environment, swiftpm_command


def main() -> None:
    if len(sys.argv) < 2 or sys.argv[1] not in {"PortfolioCLI", "PortfolioChecks"}:
        raise SystemExit("Usage: python3 tools/run-native.py PortfolioCLI <command> [arguments]")
    command = swiftpm_command("run", macos_sdk()) + sys.argv[1:]
    raise SystemExit(subprocess.run(command, env=swift_environment(), cwd=ROOT).returncode)
