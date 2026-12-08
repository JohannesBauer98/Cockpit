"""Collect executable lines from the checked-out revision on an isolated CI runner."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

from summarize import area, changed_lines, suites_for

ROOT = Path.cwd().resolve()
sys.path.insert(0, str(ROOT))


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def tracked():
    return set(output('git', 'ls-files', '-z').rstrip('\0').split('\0'))


def read_lcov(data, paths):
    files = {}
    lines = None
    for row in data.splitlines():
        if row.startswith('SF:'):
            path = Path(row[3:]).resolve()
            name = path.relative_to(ROOT).as_posix() if path.is_relative_to(ROOT) else None
            lines = files.setdefault(name, {}) if name in paths else None
        elif lines is not None and row.startswith('DA:'):
            number, count, *_ = row[3:].split(',')
            lines[int(number)] = lines.get(int(number), False) or int(count) > 0
    return files


def macos(tmp, paths):
    from tools.cockpit_tools.verification.mac_checks import run_native_checks, run_view_checks

    options = ['--enable-code-coverage', '--scratch-path', str(tmp / 'swift')]
    run('swift', 'test', *options)
    for product in ('PortfolioChecks', 'PortfolioViewChecks', 'Cockpit'):
        run('swift', 'build', *options, '--product', product)
    binaries = Path(output('swift', 'build', *options, '--show-bin-path'))
    env = dict(os.environ, LLVM_PROFILE_FILE=str(tmp / '%m-%p.profraw'), PP_LOCAL_OAUTH_CHECK='1')
    run_native_checks(binaries, env)
    run_view_checks(binaries, env)
    unit_profile = binaries / 'codecov/default.profdata'
    unit_binary, = binaries.glob('*.xctest/Contents/MacOS/*')
    combined = tmp / 'mac.profdata'
    run('xcrun', 'llvm-profdata', 'merge', '-sparse', unit_profile, *tmp.glob('*.profraw'), '-o', combined)
    data = output('xcrun', 'llvm-cov', 'export', '-format=lcov', '-skip-functions',
                  '-instr-profile', combined, binaries / 'PortfolioChecks', '-object',
                  binaries / 'PortfolioViewChecks', '-object', unit_binary, '-object', binaries / 'Cockpit')
    return read_lcov(data, paths)


def iphone(tmp, paths):
    from tools.cockpit_tools.iphone.toolchain import disposable_simulator

    result = tmp / 'phone.xcresult'
    with disposable_simulator() as device:
        run('xcodebuild', '-project', 'src/iOS/CockpitPhone.xcodeproj', '-scheme', 'CockpitPhone',
            '-destination', f'platform=iOS Simulator,id={device}', '-derivedDataPath', tmp / 'DerivedData',
            '-resultBundlePath', result, '-parallel-testing-enabled', 'NO', '-enableCodeCoverage', 'YES',
            'CODE_SIGNING_ALLOWED=YES', 'CODE_SIGN_IDENTITY=-', 'DEVELOPMENT_TEAM=', 'test')
    summary = json.loads(output('xcrun', 'xcresulttool', 'get', 'test-results', 'summary', '--path', result))
    if not summary['passedTests'] or summary.get('skippedTests', 0):
        raise ValueError('Incomplete iPhone test execution')
    # xccov can omit statically linked Swift package sources from its archive.
    # Export the complete coverage map from the app that the UI tests exercised.
    build = tmp / 'DerivedData/Build'
    profile = build / 'ProfileData' / device / 'Coverage.profdata'
    app = build / 'Products/Debug-iphonesimulator/Cockpit Portfolio.app'
    binary = app / 'Cockpit Portfolio'
    debug_dylib = app / 'Cockpit Portfolio.debug.dylib'
    objects = ['-object', debug_dylib] if debug_dylib.exists() else []
    data = output('xcrun', 'llvm-cov', 'export', '-format=lcov', '-skip-functions',
                  '-instr-profile', profile, binary, *objects)
    return read_lcov(data, paths)


def python_tools(tmp, paths):
    import coverage

    config = tmp / 'coveragerc'
    config.write_text(f'[run]\nsource = {ROOT / "tools"}\npatch = subprocess\n'
                      f'parallel = true\ndata_file = {tmp / ".coverage"}\n')
    env = dict(os.environ, COVERAGE_RCFILE=str(config))
    run(sys.executable, '-m', 'coverage', 'run', '-m', 'unittest', 'discover', '-s', 'tests/Tooling', env=env)
    cov = coverage.Coverage(config_file=str(config))
    cov.combine(strict=True)
    files = {}
    for path in paths:
        _, statements, _, missing, _ = cov.analysis2(str(ROOT / path))
        missed = set(missing)
        files[path] = {n: n not in missed for n in statements}
    return files


def website(tmp, paths):
    # Include never-loaded scripts in the denominator, even before the first website test is added.
    run('npx', '--yes', 'nyc@17.1.0', '--all', '--include=src/website/out/**/*.js',
        '--reporter=lcovonly', '--report-dir', str(tmp), '--temp-dir', str(tmp / 'nyc'),
        'node', '--test')
    return read_lcov((tmp / 'lcov.info').read_text(), paths)


COLLECTORS = {'macos': macos, 'iphone': iphone, 'python': python_tools, 'website': website}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('suite', choices=COLLECTORS)
    parser.add_argument('directory', type=Path)
    parser.add_argument('plan', type=Path)
    args = parser.parse_args()
    tmp = args.directory.resolve()
    tmp.mkdir(parents=True, exist_ok=True)
    plan = json.loads(args.plan.read_text())
    revision = output('git', 'rev-parse', 'HEAD')
    if revision != plan['head'] or args.suite not in plan['suites']:
        raise ValueError('Coverage plan does not match this revision or suite')
    diff = plan.get('paths')
    candidates = tracked() if diff is None else diff.keys()
    paths = {p for p in candidates if area(p) and args.suite in suites_for(p)}
    files = COLLECTORS[args.suite](tmp, paths)
    if diff is None:
        expected_root = {'macos': 'src/macOS/', 'iphone': 'src/iOS/', 'python': 'tools/', 'website': 'src/website/'}
        if not any(lines for p, lines in files.items() if p.startswith(expected_root[args.suite])):
            raise ValueError(f'No executable lines found for {args.suite}')
    if args.suite in ('python', 'website') and paths - files.keys():
        raise ValueError(f'Missing instrumented files: {sorted(paths - files.keys())}')
    if diff is not None:
        files = {path: changed_lines(lines, diff[path]) for path, lines in files.items()}
    result = {'revision': revision, 'files': files}
    (tmp / f'{args.suite}.json').write_text(json.dumps(result, separators=(',', ':')))


if __name__ == '__main__':
    main()
