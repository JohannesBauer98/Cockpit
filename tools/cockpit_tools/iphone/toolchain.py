"""Shared iPhone build paths, bundle validation and simulator lifecycle."""
from contextlib import contextmanager
import fcntl
import json
from pathlib import Path
import plistlib
import subprocess
from uuid import UUID, uuid4

from .. import ROOT

PHONE_CACHE = Path.home() / 'Library' / 'Caches' / 'Cockpit' / 'iPhone'


def compilation_cache_settings():
    PHONE_CACHE.mkdir(parents=True, exist_ok=True)
    return ['COMPILATION_CACHE_ENABLE_CACHING=YES',
            f'COMPILATION_CACHE_CAS_PATH={PHONE_CACHE / "CompilationCache.noindex"}']


def derived_data(sdk):
    return ROOT / '.local' / f'phone-{sdk}'


def verify_app(sdk, configuration='Debug', version=None):
    app = derived_data(sdk) / 'Build' / 'Products' / f'{configuration}-{sdk}' / 'Cockpit Portfolio.app'
    with (app / 'Info.plist').open('rb') as info:
        settings = plistlib.load(info)
    if settings.get('UIDeviceFamily') != [1]:
        raise SystemExit(f'Expected an iPhone-only app; UIDeviceFamily is {settings.get("UIDeviceFamily")!r}')
    if version and any(settings.get(key) != version for key in
                       ('CFBundleShortVersionString', 'CFBundleVersion')):
        raise SystemExit(f'The iPhone bundle version does not match {version}.')
    print(f'iPhone-only app: {app}')
    return app


def simulator_configuration():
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
            return preferred['identifier'], runtime['identifier']
    raise SystemExit('Install an iOS Simulator runtime in Xcode before running iPhone UI tests.')


def make_simulator(name, device_type, runtime):
    created = subprocess.check_output(['xcrun', 'simctl', 'create', name, device_type, runtime], text=True)
    return str(UUID(created.strip())).upper()


@contextmanager
def simulator_pool():
    """Lease the local test devices until discovery and all shards finish."""
    directory = PHONE_CACHE / 'simulators'
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / 'pool.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield directory


def pooled_simulator(directory, index, device_type, runtime):
    record = directory / f'{runtime}-{device_type}-{index}.udid'
    if record.exists():
        saved = record.read_text().strip()
        devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', '-j']))
        for device in devices['devices'].get(runtime, []):
            if (device['udid'].upper() == saved and device.get('isAvailable')
                    and device.get('deviceTypeIdentifier') == device_type):
                return saved
    device = make_simulator(f'Cockpit UI Tests {index}', device_type, runtime)
    temporary = record.with_suffix('.tmp')
    temporary.write_text(device)
    temporary.replace(record)
    return device


@contextmanager
def disposable_simulator(existing=None):
    device = str(existing or make_simulator(f'Cockpit CI {uuid4()}', *simulator_configuration())).upper()
    try:
        yield device
    finally:
        if existing is None:
            subprocess.run(['xcrun', 'simctl', 'shutdown', device], check=False)
            subprocess.run(['xcrun', 'simctl', 'delete', device], check=True)
