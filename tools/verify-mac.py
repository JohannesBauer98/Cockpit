#!/usr/bin/env python3
"""Build the selected Mac products once, run checks, and package that debug app."""
import argparse
from pathlib import Path
import subprocess
import sys
import time

from native_checks import validate_inputs, run_native_checks, run_view_checks
from native_toolchain import ROOT, macos_sdk, swift_environment, swiftpm_command


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-checks', choices=('true', 'false'), default='true')
    parser.add_argument('--output', type=Path, default=ROOT / 'dist/Cockpit.app')
    args = parser.parse_args(argv)
    native = args.native_checks == 'true'
    environment = swift_environment()
    for selector in ('PP_CHECK_MODULES', 'PP_CHECK_SUITES', 'PP_VIEW_SUITES', 'COCKPIT_OPTIMIZED_PRODUCTS'):
        environment.pop(selector, None)
    environment['PP_LOCAL_OAUTH_CHECK'] = '1'
    validate_inputs(native=native, environment=environment)
    command = swiftpm_command('build', macos_sdk()) + ['-c', 'debug']
    started = time.perf_counter()
    subprocess.run(command + ['--target', 'MacVerificationBuild' if native else 'MacAppBuild'],
                   check=True, cwd=ROOT, env=environment)
    directory = Path(subprocess.check_output(command + ['--show-bin-path'],
                     text=True, cwd=ROOT, env=environment).strip().splitlines()[-1])
    print(f'Mac combined build: {time.perf_counter() - started:.2f}s', flush=True)
    if native:
        run_native_checks(directory, environment)
    run_view_checks(directory, environment)
    # This is deliberately not a cache-only path: the successful build above
    # validated current inputs and produced Cockpit in this same invocation.
    subprocess.run([sys.executable, 'tools/build-native.py', '--debug', '--prebuilt',
                    '--output', str(args.output)], check=True, cwd=ROOT, env=environment)


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
