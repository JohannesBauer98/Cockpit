"""Run development checks and verify the affected Mac and iPhone apps."""
from __future__ import annotations
import argparse
import json
import os
import select
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from . import ROOT

APP = ROOT / '.local/dev/Cockpit.app'
MODULES = {'core', 'io', 'persistence', 'market', 'authentication', 'private'}


def modules(value: str) -> str:
    selected = set(value.split(','))
    if not selected or not selected.issubset(MODULES):
        raise argparse.ArgumentTypeError('Choose comma-separated modules: ' + ','.join(sorted(MODULES)))
    return ','.join(sorted(selected))


def affected_plan(base: str | None, paths: list[str] | None = None) -> dict:
    command = [sys.executable, 'tools/affected-checks.py']
    if base:
        command += ['--base', base]
    if paths:
        command += ['--', *paths]
    return json.loads(subprocess.check_output(command, cwd=ROOT, text=True))


def report_phone_plan(plan: dict) -> None:
    if not plan['iphone']:
        return
    if plan['iphone_tests'] is None:
        print('iPhone UI selection: full suite.', flush=True)
        for entry in plan.get('iphone_full_reasons', []):
            path = json.dumps(entry['path']) + ': ' if entry['path'] is not None else ''
            print(f"  {path}{entry['reason']}", flush=True)
    else:
        print(f"iPhone UI selection: {len(plan['iphone_tests'])} scenarios.", flush=True)
    if plan['iphone_unmapped']:
        print('Paths without an iPhone workflow mapping: ' + json.dumps(plan['iphone_unmapped']), flush=True)


def run_step(name: str, arguments: list[str], environment: dict[str, str]) -> None:
    print(name + ' …', flush=True)
    started = time.perf_counter()
    try:
        subprocess.run(arguments, cwd=ROOT, env=environment, check=True)
    finally:
        print(f'{name}: {time.perf_counter() - started:.2f}s', flush=True)


def run_smoke(data: Path, environment: dict[str, str]) -> None:
    executable = APP / 'Contents/MacOS/Cockpit'
    command = [str(executable), '--quit-on-stdin-eof']
    # Only this child reads the private pipe. Closing it also requests a quit
    # if the runner exits before it can finish the smoke test.
    app = subprocess.Popen(command, cwd=ROOT, stdin=subprocess.PIPE, start_new_session=True,
                           env={**environment, 'COCKPIT_DATA_DIR': str(data)})
    try:
        print('Mac smoke test: press Enter here when finished to quit Cockpit.', flush=True)
        while app.poll() is None:
            if select.select([sys.stdin], [], [], 0.25)[0]:
                sys.stdin.readline()
                break
    finally:
        app.stdin.close()
        try:
            status = app.wait(timeout=15)
        except subprocess.TimeoutExpired:
            raise SystemExit('Cockpit did not quit. Resolve any open dialogs in the smoke test window and close it.')
    if status:
        raise subprocess.CalledProcessError(status, command)
    print('Mac smoke test: Cockpit exited.', flush=True)


def run(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest='action', required=True)
    actions.add_parser('inspect', help='Inspect source and guides without compiling or running tests')
    check = actions.add_parser('check', help='Run selected checks; default: all native modules')
    selection = check.add_mutually_exclusive_group()
    selection.add_argument('--modules', type=modules, help='Native modules, e.g. io,persistence')
    selection.add_argument('--affected', action='store_true', help='Select checks by affected platform')
    check.add_argument('--base', help='With --affected, plan committed changes since this base instead of local edits')
    check.add_argument('--views', action='store_true', help='Run app logic checks in all language modes')
    check.add_argument('--tooling', action='store_true', help='Run Python build and release tooling tests')
    actions.add_parser('build', help='Build the debug app without launching it')
    launch = actions.add_parser('open', help='Build and open the debug app with isolated data')
    smoke = actions.add_parser('smoke', help='Build and run a Mac smoke test, then quit the app')
    verify = actions.add_parser('verify', help='Test and build the affected Mac and iPhone apps')
    verify.add_argument('--open', action='store_true', help='Run a Mac smoke test after verification when macOS is selected')
    scope = verify.add_mutually_exclusive_group()
    scope.add_argument('--base', help='Detect affected apps from committed changes since this base')
    scope.add_argument('--platform', choices=('macos', 'iphone', 'both'),
                       help='Choose apps explicitly instead of detecting them from changed paths')
    verify.add_argument('paths', nargs='*', help='Limit detection to these repository-relative paths')
    for command in (launch, smoke, verify):
        command.add_argument('--data-directory', type=Path,
                             help='Reuse a development data directory under .local (default: a fresh directory)')
    args = parser.parse_args(argv)
    if args.action == 'inspect':
        from .verification.source_inspection import main as inspect_source
        inspect_source()
        return
    if args.action == 'check' and args.base and not args.affected:
        parser.error('--base requires --affected')
    if getattr(args, 'data_directory', None) is not None:
        args.data_directory = args.data_directory.resolve()
        if not args.data_directory.is_relative_to((ROOT / '.local').resolve()):
            parser.error('--data-directory must be under this checkout\'s .local directory')
        if args.action == 'verify' and not args.open:
            parser.error('--data-directory requires --open')
    macos = iphone = False
    macos_native = True
    iphone_tests = None
    if args.action == 'verify':
        if args.paths and (args.base or args.platform):
            parser.error('Use paths, --base, or --platform to select verification scope.')
        if args.platform:
            macos, iphone = args.platform != 'iphone', args.platform != 'macos'
        else:
            plan = affected_plan(args.base, args.paths)
            macos, iphone = plan['macos'], plan['iphone']
            macos_native = plan['macos_native']
            iphone_tests = plan['iphone_tests']
            report_phone_plan(plan)
        if args.data_directory is not None and not macos:
            parser.error('--data-directory requires macOS verification')
        selected = [name for enabled, name in ((macos, 'macOS'), (iphone, 'iPhone')) if enabled]
        print('Apps to verify: ' + (', '.join(selected) or '(none)'), flush=True)
        if args.open and not macos:
            print('Skipping Mac launch: macOS is outside the verification scope.', flush=True)
    environment = dict(os.environ)
    if args.action == 'verify' or (args.action == 'check' and args.affected):
        for selector in ('PP_CHECK_MODULES', 'PP_CHECK_SUITES', 'PP_VIEW_SUITES'):
            environment.pop(selector, None)
        environment['PP_LOCAL_OAUTH_CHECK'] = '1'
    elif args.action == 'check' and args.modules:
        environment['PP_CHECK_MODULES'] = args.modules

    def run(name: str, arguments: list[str]) -> None:
        run_step(name, arguments, environment)

    py = sys.executable
    native = views = False
    tooling = args.action == 'verify'
    if args.action == 'check':
        native = bool(args.modules) or not (args.views or args.tooling or args.affected)
        views, tooling = args.views, args.tooling
        if args.affected:
            plan = affected_plan(args.base)
            native, tooling = plan['macos_native'], True
            views = views or plan['macos']
    if native:
        run('Native checks (debug)', [py, 'tools/check-native.py'])
    if views:
        run('View checks (debug)', [py, 'tests/macOS/ViewChecks/check.py'])
    if tooling:
        run('Tooling tests', [py, '-m', 'unittest', 'discover', '-s', 'tests/Tooling', '-p', 'test_*.py'])
    if macos:
        run('Mac verification (debug)', [py, 'tools/verify-mac.py', '--native-checks',
            str(macos_native).lower(), '--output', str(APP)])
    elif args.action in {'build', 'open', 'smoke'}:
        run('Mac app build (debug)', [py, 'tools/build-mac.py', '--debug', '--output', str(APP)])
    if iphone:
        run('iPhone simulator build and UI tests',
            [py, 'tools/test-phone.py', '--create', '--selection-json', json.dumps(iphone_tests)])
        run('iPhone device build (debug)', [py, 'tools/build-phone.py', '--sdk', 'iphoneos'])
    if args.action in {'open', 'smoke'} or (macos and args.open):
        local = ROOT / '.local'
        local.mkdir(exist_ok=True)
        data = args.data_directory or Path(tempfile.mkdtemp(prefix='smoke.', dir=local))
        data.mkdir(parents=True, exist_ok=True)
        print(f'Development data: {data}', flush=True)
        if args.action == 'open':
            run('Open app', ['open', '-n', '--env', f'COCKPIT_DATA_DIR={data}', str(APP)])
        else:
            run_smoke(data, environment)


def main() -> None:
    try:
        run()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
    except KeyboardInterrupt:
        raise SystemExit(130)
