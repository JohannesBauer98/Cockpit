#!/usr/bin/env python3
"""Run the iPhone UI suite with synthetic data on a caller-owned simulator."""
from __future__ import annotations

import argparse
import subprocess
from uuid import UUID, uuid4

from native_toolchain import ROOT
from phone_toolchain import derived_data, disposable_simulator, verify_app




def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    devices = parser.add_mutually_exclusive_group(required=True)
    devices.add_argument('--simulator', type=UUID, help='UDID of a dedicated iPhone simulator')
    devices.add_argument('--create', action='store_true', help='Create and remove a disposable iPhone simulator')
    parser.add_argument('--only', action='append', default=[], metavar='TEST',
                        help='Run one CockpitPhoneUITests method; repeat for several methods')
    args = parser.parse_args()
    data = derived_data('iphonesimulator')
    results = ROOT / '.local' / 'phone-tests' / f'{uuid4()}.xcresult'
    results.parent.mkdir(parents=True, exist_ok=True)
    with disposable_simulator(args.simulator) as device_id:
        try:
            subprocess.run(['xcrun', 'simctl', 'bootstatus', device_id, '-b'], check=True)
            subprocess.run([
                'xcodebuild', '-project', 'native/iOS/CockpitPhone.xcodeproj', '-scheme', 'CockpitPhone',
                '-destination', f'platform=iOS Simulator,id={device_id}',
                '-derivedDataPath', str(data), '-resultBundlePath', str(results),
                '-parallel-testing-enabled', 'NO', 'ONLY_ACTIVE_ARCH=YES',
                # Xcode injects a local simulator application identifier so the test app can use Keychain.
                'CODE_SIGNING_ALLOWED=YES', 'CODE_SIGN_IDENTITY=-', 'DEVELOPMENT_TEAM=',
                *('-only-testing:CockpitPhoneUITests/CockpitPhoneUITests/' + name for name in args.only),
                'test',
            ], cwd=ROOT, check=True)
            verify_app('iphonesimulator')
        finally:
            if results.exists():
                print(f'iPhone test evidence: {results}', flush=True)


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
