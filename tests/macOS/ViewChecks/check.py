#!/usr/bin/env python3
"""Run the view and application-model checks against the same SwiftPM module as the app."""
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from tools.cockpit_tools.verification.mac_checks import validate_inputs, run_view_checks
from tools.cockpit_tools import ROOT
from tools.cockpit_tools.toolchain import macos_sdk, swift_environment, swiftpm_command


def main():
    validate_inputs(native=False)
    command = swiftpm_command('build', macos_sdk()) + ['-c', 'debug']
    environment = swift_environment()
    subprocess.run(command + ['--product', 'PortfolioViewChecks'], check=True, env=environment, cwd=ROOT)
    directory = Path(subprocess.check_output(
        command + ['--show-bin-path'], env=environment, text=True, cwd=ROOT).strip().splitlines()[-1])
    run_view_checks(directory, environment)


if __name__ == '__main__':
    main()
