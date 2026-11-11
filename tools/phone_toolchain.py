"""Shared iPhone build paths, bundle validation and simulator lifecycle."""
from contextlib import contextmanager
import json
import plistlib
import subprocess
from uuid import UUID, uuid4

from native_toolchain import ROOT


def derived_data(sdk):
    return ROOT / '.local' / f'phone-{sdk}'


def verify_app(sdk, configuration='Debug', version=None):
    app = derived_data(sdk) / 'Build' / 'Products' / f'{configuration}-{sdk}' / 'Cockpit.app'
    with (app / 'Info.plist').open('rb') as info:
        settings = plistlib.load(info)
    if settings.get('UIDeviceFamily') != [1]:
        raise SystemExit(f'Expected an iPhone-only app; UIDeviceFamily is {settings.get("UIDeviceFamily")!r}')
    if version and any(settings.get(key) != version for key in
                       ('CFBundleShortVersionString', 'CFBundleVersion')):
        raise SystemExit(f'The iPhone bundle version does not match {version}.')
    print(f'iPhone-only app: {app}')
    return app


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
                'xcrun', 'simctl', 'create', f'Cockpit CI {uuid4()}',
                preferred['identifier'], runtime['identifier'],
            ], text=True)
            return UUID(created.strip())
    raise SystemExit('Install an iOS Simulator runtime in Xcode before running iPhone UI tests.')


@contextmanager
def disposable_simulator(existing=None):
    device = str(existing or make_simulator()).upper()
    try:
        yield device
    finally:
        if existing is None:
            subprocess.run(['xcrun', 'simctl', 'shutdown', device], check=False)
            subprocess.run(['xcrun', 'simctl', 'delete', device], check=True)
