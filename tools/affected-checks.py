#!/usr/bin/env python3
"""Select Mac and iPhone checks for local development and native CI."""
import argparse
from fnmatch import fnmatchcase
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PLATFORM_PATHS = {
    'macos': (
        'src/macOS/**', 'tests/macOS/**', 'tests/Checks/**', 'tests/Unit/**',
        'tests/Support/ReferenceCases/**', 'tools/build-native.py', 'tools/build-dmg.py',
        'tools/check-native.py', 'tools/native_bundle.py', 'tools/native_icon.py',
        'tools/icon.swift', 'tools/capture-screenshots.py', '.github/workflows/pr-screenshots.yml',
    ),
    'iphone': (
        'src/iOS/**', 'tests/iOS/**', 'tools/build-phone.py', 'tools/test-phone.py',
        'tools/phone_toolchain.py', 'tools/capture-phone.py',
    ),
}
PROSE_PATHS = ('README.md', 'docs/QUICKSTART.md', 'docs/images/*.png')
PACKAGE_PATHS = (
    '.github/workflows/native.yml', 'Package.swift', 'src/macOS/Resources/**',
    'ThirdParty/**', 'tools/build-native.py', 'tools/build-dmg.py', 'tools/native_toolchain.py',
    'tools/native_bundle.py', 'tools/native_icon.py', 'tools/icon.swift', 'tools/release-native.py',
    'tools/package-native.py', 'tools/native_release.py', 'tools/oracle/upstream.json', 'LICENSE', 'NOTICE',
)


def matches(path, patterns):
    return any(fnmatchcase(path, pattern) for pattern in patterns)


def plan(paths, *, full=False, package=False, platform='both'):
    if full or package or not paths:
        return {'macos': platform != 'iphone', 'iphone': platform != 'macos', 'package': package}
    relevant = [path for path in paths if not matches(path, PROSE_PATHS)]
    # Shared and unclassified paths exercise both apps.
    macos = any(not matches(path, PLATFORM_PATHS['iphone']) for path in relevant)
    iphone = any(not matches(path, PLATFORM_PATHS['macos']) for path in relevant)
    return {'macos': macos, 'iphone': iphone,
            'package': macos and any(matches(path, PACKAGE_PATHS) for path in relevant)}


def changed_paths(base):
    commands = [['git', 'diff', '--no-renames', '--name-only', '-z']]
    if base:
        commands[0].append(f'{base}...HEAD')
    else:
        commands += [
            ['git', 'diff', '--cached', '--no-renames', '--name-only', '-z'],
            ['git', 'ls-files', '--others', '--exclude-standard', '-z'],
        ]
    return {path for command in commands
            for path in subprocess.check_output(command, cwd=ROOT).decode().split('\0') if path}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base', help='Compare committed changes with this base')
    parser.add_argument('--full', action='store_true')
    parser.add_argument('--package', action='store_true', help='Require checks and a release disk image')
    parser.add_argument('--platform', choices=('both', *PLATFORM_PATHS), default='both')
    parser.add_argument('paths', nargs='*')
    args = parser.parse_args()
    if args.platform != 'both' and (not args.full or args.package and args.platform == 'iphone'):
        parser.error('Use --platform with --full; --package requires macOS.')
    if args.base and args.paths:
        parser.error('Choose either --base or explicit paths.')
    paths = args.paths or ([] if args.full or args.package else changed_paths(args.base))
    print(json.dumps(plan(paths, full=args.full, package=args.package, platform=args.platform)))


if __name__ == '__main__':
    main()
