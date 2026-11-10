#!/usr/bin/env python3
"""Run the iPhone UI suite with synthetic data on a caller-owned simulator."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
from uuid import UUID, uuid4

ROOT = Path(__file__).resolve().parents[1]


def make_simulator() -> UUID:
    runtimes = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'runtimes', '-j']))['runtimes']
    ios_prefix = 'com.apple.CoreSimulator.SimRuntime.iOS-'

    def priority(runtime: dict) -> tuple[bool, tuple[int, ...]]:
        version = runtime['version']
        # A device-specific runtime can share the version of the standard one.
        return runtime['identifier'] == ios_prefix + version.replace('.', '-'), tuple(map(int, version.split('.')))

    available = sorted(
        (r for r in runtimes if r.get('isAvailable') and not r.get('isInternal')
         and r['identifier'].startswith(ios_prefix)),
        key=priority, reverse=True)
    for runtime in available:
        phones = [d for d in runtime.get('supportedDeviceTypes', []) if d.get('productFamily') == 'iPhone']
        if phones:
            preferred = next((d for d in phones if d['name'].endswith(('17e', '16e'))), phones[0])
            created = subprocess.check_output([
                'xcrun', 'simctl', 'create', f'Cockpit tests {uuid4()}',
                preferred['identifier'], runtime['identifier'],
            ], text=True)
            return UUID(created.strip())
    raise SystemExit('Install an iOS Simulator runtime in Xcode before running iPhone UI tests.')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    devices = parser.add_mutually_exclusive_group(required=True)
    devices.add_argument('--simulator', type=UUID, help='UDID of a dedicated iPhone simulator')
    devices.add_argument('--create', action='store_true', help='Create and remove a disposable iPhone simulator')
    args = parser.parse_args()
    data = ROOT / '.local' / 'phone-iphonesimulator'
    results = ROOT / '.local' / 'phone-tests' / f'{uuid4()}.xcresult'
    results.parent.mkdir(parents=True, exist_ok=True)
    device = make_simulator() if args.create else args.simulator
    device_id = str(device).upper()
    try:
        subprocess.run(['xcrun', 'simctl', 'bootstatus', device_id, '-b'], check=True)
        subprocess.run([
            'xcodebuild', '-project', 'native/iOS/CockpitPhone.xcodeproj', '-scheme', 'CockpitPhone',
            '-destination', f'platform=iOS Simulator,id={device_id}',
            '-derivedDataPath', str(data), '-resultBundlePath', str(results),
            '-parallel-testing-enabled', 'NO', 'ONLY_ACTIVE_ARCH=YES',
            # Xcode injects a local simulator application identifier so the test app can use Keychain.
            'CODE_SIGNING_ALLOWED=YES', 'CODE_SIGN_IDENTITY=-', 'DEVELOPMENT_TEAM=', 'test',
        ], cwd=ROOT, check=True)
    finally:
        if results.exists():
            print(f'iPhone test evidence: {results}', flush=True)
        if args.create:
            subprocess.run(['xcrun', 'simctl', 'shutdown', device_id], check=False)
            subprocess.run(['xcrun', 'simctl', 'delete', device_id], check=True)


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
