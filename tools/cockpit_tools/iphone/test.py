"""Build the iPhone test products once and run every selected test on isolated simulators."""
from __future__ import annotations

import argparse
import json
import plistlib
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from pathlib import Path
import re
import subprocess
from time import perf_counter
from uuid import UUID, uuid4

from .. import ROOT
from .toolchain import (compilation_cache_settings, derived_data, disposable_simulator, pooled_simulator,
                        simulator_configuration, simulator_pool, verify_app)

SUITE = 'CockpitPhoneUITests/CockpitPhoneUITests/'
PROJECT = 'src/iOS/CockpitPhone.xcodeproj'
# Approximate seconds for long flows, from a serial suite. Other tests start at 30 s.
DURATIONS = {
    'testBackupRoundTripThroughFiles': 125,
    'testLinkedPortfolioSavesBackToSelectedFile': 95,
    'testAutomaticDeliveryWithdrawalAndInterestPlans': 82,
    'testJournalExportsSelectionAndDeletesSelectedRows': 79,
    'testHistoricalQuoteCSVRoundTripThroughFiles': 74,
    'testFlexMapsEachSourceAccount': 71,
    'testForeignCurrencyTransferOpensBothLegsAndUndoRestoresThem': 71,
    'testDashboardUsesSavedChartProfileAndLayout': 71,
    'testPPXMLRoundTripThroughFilesAndCancelReplacement': 70,
}


def shards(tests, workers):
    groups = [[] for _ in range(min(workers, len(tests)))]
    weights = [0] * len(groups)
    duration = lambda test: DURATIONS.get(test.removeprefix(SUITE), 30)
    for test in sorted(tests, key=lambda test: (-duration(test), test)):
        index = min(range(len(groups)), key=lambda i: (weights[i], len(groups[i]), i))
        groups[index].append(test)
        weights[index] += duration(test)
    return [sorted(group) for group in groups]


def destination(device):
    return ['-destination', f'platform=iOS Simulator,id={device}']


def build(data, device, run_dir):
    products = data / 'Build' / 'Products'
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version'], text=True).strip()
    pattern = f'CockpitPhone_iphonesimulator{sdk}-*.xctestrun'
    for previous in products.glob(pattern):
        previous.unlink()
    # The simulator app needs a local application identifier for Keychain tests.
    log = run_dir / 'build.log'
    with log.open('w') as output:
        result = subprocess.run([
            'xcodebuild', '-project', PROJECT, '-scheme', 'CockpitPhone', *destination(device),
            '-derivedDataPath', str(data), 'CODE_SIGNING_ALLOWED=YES', 'CODE_SIGN_IDENTITY=-',
            'DEVELOPMENT_TEAM=', *compilation_cache_settings(), '-showBuildTimingSummary', 'build-for-testing',
        ], cwd=ROOT, stdout=output, stderr=subprocess.STDOUT)
    if result.returncode:
        print('\n'.join(log.read_text(errors='replace').splitlines()[-50:]), flush=True)
        result.check_returncode()
    _, heading, timing = log.read_text(errors='replace').rpartition('Build Timing Summary')
    if heading:
        print(heading + timing, flush=True)
    specifications = list(products.glob(pattern))
    if len(specifications) != 1:
        raise SystemExit(f'Xcode did not emit exactly one test run specification. See {log}.')
    return specifications[0]

def parse_tests(text):
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    if lines and lines[0] == 'Plan CockpitPhone':
        lines.pop(0)
    tests = [line.removesuffix('()') for line in lines]
    if not tests or len(set(tests)) != len(tests) or any(
            not re.fullmatch(r'CockpitPhoneUITests/\w+/test\w+', test) for test in tests):
        raise ValueError('Unexpected XCTest discovery output')
    return tests


def parse_selection(value):
    try:
        methods = json.loads(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError('Expected JSON null or a nonempty list of XCTest methods') from error
    if methods is None:
        return []
    if (not isinstance(methods, list) or not methods
            or any(not isinstance(name, str) or not re.fullmatch(r'test\w+', name) for name in methods)
            or len(methods) != len(set(methods))):
        raise argparse.ArgumentTypeError('Expected JSON null or a nonempty list of distinct XCTest methods')
    return methods


def enumerate_tests(specification, device, run_dir):
    path = run_dir / 'tests.txt'
    subprocess.run([
        'xcodebuild', '-xctestrun', str(specification), *destination(device),
        '-derivedDataPath', str(run_dir / 'discovery'), '-enumerate-tests', '-test-enumeration-style', 'flat', '-test-enumeration-format', 'text',
        '-test-enumeration-output-path', str(path), 'test-without-building',
    ], cwd=ROOT, check=True)
    try:
        return parse_tests(path.read_text())
    except ValueError as error:
        raise SystemExit(f'{error}: {path}')


def select_tests(only, specification, device, run_dir):
    selectors = set(only)
    if selectors and all(re.fullmatch(r'CockpitPhoneUITests/\w+/test\w+', name) for name in selectors):
        tests = sorted(selectors)
        (run_dir / 'tests.txt').write_text('\n'.join(tests) + '\n')
        return tests

    discovered = enumerate_tests(specification, device, run_dir)
    if not selectors:
        return discovered
    selected = [test for test in discovered if test in selectors or test.rsplit('/', 1)[1] in selectors]
    missing = selectors.difference(selected, (test.rsplit('/', 1)[1] for test in selected))
    if missing:
        raise SystemExit('Unknown iPhone tests: ' + ', '.join(sorted(missing)))
    return selected


def recorded_cases(nodes):
    for node in nodes:
        if node['nodeType'] == 'Test Case':
            identifier = '/'.join(node.get('nodeIdentifierURL', '').rsplit('/', 3)[-3:])
            yield identifier, node.get('result')
        else:
            yield from recorded_cases(node.get('children', []))


def reset_test_app(device, bundle_id, output):
    simctl = ['xcrun', 'simctl']
    apps = subprocess.check_output([*simctl, 'listapps', device], stderr=output)
    xml = subprocess.check_output(['plutil', '-convert', 'xml1', '-o', '-', '--', '-'], input=apps, stderr=output)
    if bundle_id in plistlib.loads(xml):
        subprocess.run([*simctl, 'uninstall', device, bundle_id], check=True, stdout=output, stderr=subprocess.STDOUT)
    subprocess.run([*simctl, 'keychain', device, 'reset'], check=True, stdout=output, stderr=subprocess.STDOUT)


def run_shard(specification, device, tests, run_dir, index, clean_bundle=None):
    results = run_dir / f'shard-{index}.xcresult'
    log = results.with_suffix('.log')
    with log.open('w') as output:
        started = perf_counter()
        boot = subprocess.run(['xcrun', 'simctl', 'bootstatus', device, '-b'], check=False,
                              stdout=output, stderr=subprocess.STDOUT)
        if boot.returncode:
            return boot.returncode
        if clean_bundle:
            reset_test_app(device, clean_bundle, output)
        print(f'iPhone shard {index}: simulator ready in {perf_counter() - started:.2f}s', flush=True)
        result = subprocess.run([
            'xcodebuild', '-xctestrun', str(specification), *destination(device),
            '-derivedDataPath', str(run_dir / f'shard-{index}-derived'),
            '-resultBundlePath', str(results), '-parallel-testing-enabled', 'NO',
            *(f'-only-testing:{test}' for test in tests), 'test-without-building',
        ], cwd=ROOT, stdout=output, stderr=subprocess.STDOUT)
    print(f'iPhone shard {index}: exit {result.returncode}. Evidence: {results}', flush=True)
    # Surface summaries and assertion failures without interleaving full XCTest logs.
    for line in log.read_text(errors='replace').splitlines():
        if ('Executed ' in line and ' tests, ' in line) or ' error: -[' in line:
            print(f'[shard {index}] {line.strip()}', flush=True)
    if result.returncode:
        return result.returncode
    report = json.loads(subprocess.check_output([
        'xcrun', 'xcresulttool', 'get', 'test-results', 'tests', '--path', str(results),
    ], cwd=ROOT, text=True))
    actual = sorted(recorded_cases(report['testNodes']))
    expected = sorted((test, 'Passed') for test in tests)
    if actual != expected:
        print(f'iPhone shard {index}: expected {expected}, xcresult recorded {actual}.', flush=True)
        return 1
    return 0


def run() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    devices = parser.add_mutually_exclusive_group()
    parser.epilog = 'By default, reuse dedicated local simulators and leave them booted between runs.'
    devices.add_argument('--simulator', type=UUID, help='UDID of a dedicated iPhone simulator')
    devices.add_argument('--create', action='store_true', help='Create and remove disposable iPhone simulators')
    parser.add_argument('--workers', type=int, choices=(1, 2), help='Simulator count (default: 2 for the full suite, 1 for selected tests or an explicit device)')
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument('--only', action='append', default=[], metavar='TEST',
                           help='Run a method name or target/class/method; fully qualified selections skip discovery')
    selection.add_argument('--selection-json', type=parse_selection, metavar='JSON',
                           help='Planned test methods (nonempty JSON list), or null for the full suite')
    args = parser.parse_args()
    only = args.selection_json if args.selection_json is not None else args.only
    workers = args.workers or (1 if args.simulator or only else 2)
    if args.simulator and workers != 1:
        parser.error('--simulator requires one worker.')
    run_dir = ROOT / '.local' / 'phone-tests' / str(uuid4())
    run_dir.mkdir(parents=True)
    print(f'iPhone test evidence: {run_dir}', flush=True)
    with ExitStack() as stack:
        managed_pool = not args.create and not args.simulator
        if managed_pool:
            directory = stack.enter_context(simulator_pool())
            configuration = simulator_configuration()

        def acquire(index):
            if managed_pool:
                return pooled_simulator(directory, index, *configuration)
            return stack.enter_context(disposable_simulator(args.simulator))

        first = acquire(1)
        build_started = perf_counter()
        specification = build(derived_data('iphonesimulator'), first, run_dir)
        print(f'iPhone simulator test build: {perf_counter() - build_started:.2f}s', flush=True)
        app = verify_app('iphonesimulator')
        clean_bundle = None
        if managed_pool:
            with (app / 'Info.plist').open('rb') as info:
                clean_bundle = plistlib.load(info)['CFBundleIdentifier']
        tests = select_tests(only, specification, first, run_dir)
        groups = shards(tests, workers)
        simulators = [first] + [acquire(index) for index in range(2, len(groups) + 1)]
        assignments = list(enumerate(zip(simulators, groups), 1))
        print(f'iPhone UI tests: {len(tests)} selected across {len(groups)} simulator(s)', flush=True)
        for index, (device, group) in assignments:
            print(f'iPhone shard {index}: {len(group)} selected on {device}. Log: {run_dir / f"shard-{index}.log"}',
                  flush=True)
        tests_started = perf_counter()
        with ThreadPoolExecutor(max_workers=len(groups)) as pool:
            results = [pool.submit(run_shard, specification, device, group, run_dir, index, clean_bundle)
                       for index, (device, group) in assignments]
            statuses = [result.result() for result in results]
        print(f'iPhone simulator boot and UI tests: {perf_counter() - tests_started:.2f}s', flush=True)
    raise SystemExit(next((status for status in statuses if status), 0))


def main() -> None:
    try:
        run()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output)
        raise SystemExit(error.returncode)
