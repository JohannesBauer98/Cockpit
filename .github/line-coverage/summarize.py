"""Combine coverage by (repository path, executable line) and intersect it with the Git diff."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

SUITES = ('macos', 'iphone', 'python', 'website')


def measure(directory, suites, revision):
    merged = {}
    missing = []
    for suite in suites:
        path = directory / suite / 'lines.json'
        if not path.exists():
            missing.append(suite)
            continue
        result = json.loads(path.read_text())
        if result['revision'] != revision:
            missing.append(suite)
            continue
        for name, lines in result['files'].items():
            target = merged.setdefault(name, {})
            for line, hit in lines.items():
                number = int(line)
                target[number] = target.get(number, False) or hit
    return merged, missing


def area(name):
    if name.startswith(('src/Shared/', 'src/macOS/', 'src/iOS/')) and name.endswith('.swift'):
        return None if name.startswith('src/iOS/PreviewHost/') else 'Swift app'
    if name.startswith('tools/') and name.endswith('.py'):
        return 'Python tools'
    if name.startswith('src/website/out/') and name.endswith('.js'):
        return 'Website JavaScript'
    return None


def counts(lines):
    return [sum(lines.values()), len(lines)]


def totals(files):
    result = {}
    for name, lines in files.items():
        bucket = result.setdefault(area(name), [0, 0])
        hit, total = counts(lines)
        bucket[0] += hit
        bucket[1] += total
    return result


def git(*args):
    return subprocess.check_output(['git', *args]).decode()


def changes(base, head):
    # NUL-delimited paths keep tabs, spaces, non-ASCII names and pure renames intact.
    fields = iter(git('diff', '--name-status', '--find-renames', '-z', base, head).rstrip('\0').split('\0'))
    for status in fields:
        if not status:
            continue
        old = next(fields)
        new = next(fields) if status.startswith('R') else old
        if status != 'D' and area(new):
            yield new, None if status == 'A' or not area(old) else old


def diff_scope(base, head):
    """Map new paths to inclusive line ranges. None denotes a whole new file."""
    scope = {}
    for new, old in changes(base, head):
        if old is None:
            scope[new] = None
            continue
        patch = git('diff', '--no-ext-diff', '--no-textconv', '--unified=0', f'{base}:{old}', f'{head}:{new}')
        intervals = []
        for start, count in re.findall(r'^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@', patch, re.M):
            length = int(count or '1')
            if length:
                intervals.append((int(start), int(start) + length - 1))
        if intervals:
            scope[new] = intervals
    return scope


def suites_for(path):
    if path.startswith('src/Shared/'):
        return ('macos', 'iphone')
    if path.startswith('src/macOS/'):
        return ('macos',)
    if path.startswith('src/iOS/'):
        return ('iphone',)
    if path.startswith('tools/'):
        return ('python',)
    return ('website',)


def changed_lines(executable, intervals):
    if intervals is None:
        return executable
    touched = {n for start, end in intervals for n in range(start, end + 1)}
    return {n: hit for n, hit in executable.items() if n in touched}


def plan(event):
    head = git('rev-parse', 'HEAD').strip()
    if 'pull_request' not in event:
        return {'head': head, 'suites': list(SUITES), 'tag': os.environ['GITHUB_REF_NAME']}
    base = git('merge-base', event['pull_request']['base']['sha'], head).strip()
    scope = diff_scope(base, head)
    suites = {suite for path in scope for suite in suites_for(path)}
    return {'head': head, 'base': base, 'pr': event['number'], 'paths': scope,
            'suites': sorted(suites)}


def release_summary(report):
    message = [f'## Line coverage for {report["tag"]}', '', f'Commit `{report["head"]}`', '']
    if report['missing']:
        message.append('**Incomplete** · missing results: ' + ', '.join(report['missing']))
    else:
        areas = report['areas']
        hit, total = report['overall']
        pct = f'{100 * hit / total:.1f}%' if total else 'N/A'
        message += [f'**Overall line coverage: {pct}** ({hit:,} of {total:,} executable lines)', '',
                    '| Area | Covered lines | Executable lines |', '|---|---:|---:|']
        for name, (covered, executable) in sorted(areas.items()):
            message.append(f'| {name} | {covered:,} | {executable:,} |')
    return '\n'.join(message) + '\n'


def report_for(measurement, directory):
    files, missing = measure(directory, measurement['suites'], measurement['head'])
    if 'tag' in measurement:
        areas = totals(files) if not missing else {}
        overall = [sum(hit for hit, _ in areas.values()), sum(total for _, total in areas.values())]
        return {'tag': measurement['tag'], 'head': measurement['head'], 'missing': missing,
                'overall': None if missing else overall, 'areas': areas}
    rows = []
    for path, lines in sorted(files.items()):
        if lines:
            rows.append({'file': path, 'counts': counts(lines),
                         'uncovered': sorted(n for n, hit in lines.items() if not hit)})
    return {'pr': measurement['pr'], 'base': measurement['base'], 'head': measurement['head'],
            'missing_head': missing, 'changes': rows}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=('plan', 'report'))
    parser.add_argument('directory', type=Path)
    args = parser.parse_args()
    args.directory.mkdir(exist_ok=True, parents=True)
    if args.action == 'plan':
        measurement = plan(json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text()))
        (args.directory / 'plan.json').write_text(json.dumps(measurement))
        with Path(os.environ['GITHUB_OUTPUT']).open('a') as outputs:
            print('suites=' + json.dumps(measurement['suites']), file=outputs)
        return
    measurement = json.loads((args.directory / 'coverage-plan/plan.json').read_text())
    report = report_for(measurement, args.directory)
    (args.directory / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    if 'tag' in report:
        with Path(os.environ['GITHUB_STEP_SUMMARY']).open('a') as summary:
            summary.write(release_summary(report))


if __name__ == '__main__':
    main()
