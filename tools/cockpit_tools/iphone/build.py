"""Build the iPhone app with full Xcode. The build never uses signing credentials."""
from __future__ import annotations

import argparse
import re
import subprocess

from .. import ROOT
from .toolchain import compilation_cache_settings, derived_data, verify_app

DESTINATIONS = {
    'iphonesimulator': 'generic/platform=iOS Simulator',
    'iphoneos': 'generic/platform=iOS',
}


def run() -> None:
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
    subprocess.run([
        'xcodebuild', '-project', 'src/iOS/CockpitPhone.xcodeproj', '-scheme', 'CockpitPhone',
        '-destination', DESTINATIONS[args.sdk], '-derivedDataPath', str(derived_data(args.sdk)),
        '-configuration', args.configuration, '-showBuildTimingSummary',
        'CODE_SIGNING_ALLOWED=NO', *compilation_cache_settings(), *version_settings, 'build',
    ], cwd=ROOT, check=True)
    verify_app(args.sdk, args.configuration, args.version)


def main() -> None:
    try:
        run()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
