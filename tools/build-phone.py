#!/usr/bin/env python3
"""Build the iPhone app with full Xcode. The build never uses signing credentials."""
from __future__ import annotations

import argparse
import plistlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DESTINATIONS = {
    'iphonesimulator': 'generic/platform=iOS Simulator',
    'iphoneos': 'generic/platform=iOS',
}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sdk', choices=DESTINATIONS, default='iphonesimulator')
    parser.add_argument('--configuration', choices=('Debug', 'Release'), default='Debug')
    parser.add_argument('--version', help='Override the bundle version with MAJOR.MINOR.PATCH')
    args = parser.parse_args()
    if args.version and not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', args.version):
        parser.error('Use a version like 0.4.4.')
    version_settings = (
        [f'MARKETING_VERSION={args.version}', f'CURRENT_PROJECT_VERSION={args.version}']
        if args.version else []
    )
    derived_data = ROOT / '.local' / f'phone-{args.sdk}'
    subprocess.run([
        'xcodebuild', '-project', 'native/iOS/CockpitPhone.xcodeproj', '-scheme', 'CockpitPhone',
        '-destination', DESTINATIONS[args.sdk], '-derivedDataPath', str(derived_data),
        '-configuration', args.configuration, 'CODE_SIGNING_ALLOWED=NO', *version_settings, 'build',
    ], cwd=ROOT, check=True)
    app = derived_data / 'Build' / 'Products' / f'{args.configuration}-{args.sdk}' / 'Cockpit.app'
    with (app / 'Info.plist').open('rb') as info:
        settings = plistlib.load(info)
    if settings.get('UIDeviceFamily') != [1]:
        raise SystemExit(f'Expected an iPhone-only app; UIDeviceFamily is {settings.get("UIDeviceFamily")!r}')
    if args.version and any(settings.get(key) != args.version for key in
                            ('CFBundleShortVersionString', 'CFBundleVersion')):
        raise SystemExit(f'The iPhone bundle version does not match {args.version}.')
    print(f'iPhone-only app: {app}')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
