"""Combine coverage by (repository path, executable line) and intersect it with the Git diff."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

SUITES = ('macos', 'iphone', 'python', 'website')


def measure(directory, side, revision):
    merged = {}
    missing = []
    for suite in SUITES:
        path = directory / f'{side}-{suite}' / 'lines.json'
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


def changed_lines(base, head, new, old, executable):
    if old is None:
        return executable
    patch = git('diff', '--no-ext-diff', '--no-textconv', '--unified=0', f'{base}:{old}', f'{head}:{new}')
    touched = set()
    for start, count in re.findall(r'^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@', patch, re.M):
        touched.update(range(int(start), int(start) + int(count or '1')))
    return {n: hit for n, hit in executable.items() if n in touched}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('base')
    parser.add_argument('head')
    parser.add_argument('artifacts', type=Path)
    parser.add_argument('report', type=Path)
    args = parser.parse_args()
    base, head = args.base, args.head
    baseline, missing_base = measure(args.artifacts, 'base', base)
    candidate, missing_head = measure(args.artifacts, 'head', head)
    rows = []
    for new, old in changes(base, head):
        lines = changed_lines(base, head, new, old, candidate.get(new, {}))
        if lines:
            rows.append({'file': new, 'counts': counts(lines),
                         'uncovered': sorted(n for n, hit in lines.items() if not hit)})
    pr = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())['number']
    report = {'pr': pr, 'base': base, 'head': head, 'missing_base': missing_base, 'missing_head': missing_head,
              'base_counts': totals(baseline), 'head_counts': totals(candidate), 'changes': rows}
    args.report.write_text(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
