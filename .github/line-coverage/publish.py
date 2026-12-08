"""Publish one informational comment. Read data only; never load code from a PR or its artifacts."""
import itertools
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from urllib.parse import quote, urlencode

MARKER = '<!-- cockpit-pr-line-coverage -->'
AREAS = ['Swift app', 'Python tools', 'Website JavaScript']
SUITES = {'macos', 'iphone', 'python', 'website'}


def api(path, *args, body=None):
    command = ['gh', 'api', path, *args]
    if body is not None:
        command += ['--input', '-']
    return json.loads(subprocess.check_output(command, input=json.dumps(body) if body else None, text=True))


def count(value):
    hits, total = value
    if not all(type(n) is int for n in (hits, total)) or not 0 <= hits <= total:
        raise ValueError('Invalid line counts')
    return hits, total


def combine(pairs):
    hits = total = 0
    for value in pairs:
        h, t = count(value)
        hits += h
        total += t
    return hits, total


def percent(value):
    h, t = value
    return f'{100 * h / t:.1f}%' if t else 'N/A'


def ranges(numbers):
    for _, group in itertools.groupby(enumerate(numbers), key=lambda x: x[1] - x[0]):
        items = [n for _, n in group]
        yield items[0], items[-1]


def render(report, repo, url):
    old, new = (report[key] for key in ('base_counts', 'head_counts'))
    base_missing, head_missing = (set(report[key]) for key in ('missing_base', 'missing_head'))
    if (base_missing | head_missing) - SUITES or (set(old) | set(new)) - set(AREAS):
        raise ValueError('Unknown coverage area')
    base = combine(old.values())
    head = combine(new.values())
    rows = report['changes']
    changed = combine(r['counts'] for r in rows)
    delta = '—'
    if not (base_missing or head_missing) and base[1] and head[1]:
        delta = f'{100 * (head[0]/head[1] - base[0]/base[1]):+.1f} pp'
    message = ['### Test coverage', '']
    for side, missing in [('PR', head_missing), ('Base', base_missing)]:
        if missing:
            message += [f'**Incomplete · {side} results missing: {", ".join(sorted(missing))}**', '']
    changed_metric = (f'{percent(changed)} · {changed[0]:,} of {changed[1]:,}' if changed[1]
                      else 'N/A · no changed executable lines in scope')
    message += ['| Metric | This PR | Base | Change |', '|---|---:|---:|---:|',
                f'| Overall line coverage | {"Incomplete" if head_missing else percent(head)} | '
                f'{"Incomplete" if base_missing else percent(base)} | {delta} |',
                f'| Changed lines covered | {"Incomplete" if head_missing else changed_metric} | — | — |']
    if not head_missing:
        message += ['', '<details><summary>Coverage by area</summary>', '',
                    '| Area | Covered executable lines |', '|---|---:|']
        for name in AREAS:
            h, t = count(new.get(name, [0, 0]))
            message.append(f'| {name} | {h:,} / {t:,} ({percent((h, t))}) |')
        message += ['', '</details>']
        misses = [r for r in rows if r['uncovered']]
        if misses:
            message += ['', f'**{changed[1] - changed[0]:,} changed executable lines were not exercised.**',
                        '', '| File | Covered | Uncovered lines |', '|---|---:|---|']
        for row in misses[:20]:
            path = row['file']
            # No Markdown, mentions, raw HTML or artifact-provided URLs in the comment.
            label = re.sub(r'[^\w./ -]', '·', path)[:180]
            numbers = row['uncovered']
            if any(type(n) is not int or n < 1 for n in numbers):
                raise ValueError('Invalid line number')
            src = f'https://github.com/{repo}/blob/{report["head"]}/{quote(path, safe="/")}'
            links = []
            for start, end in itertools.islice(ranges(numbers), 6):
                suffix = '' if end == start else f'–{end}'
                anchor = f'#L{start}' + ('' if end == start else f'-L{end}')
                links.append(f'[{start}{suffix}]({src}{anchor})')
            h, t = count(row['counts'])
            message.append(f'| `{label}` | {h} of {t} | {", ".join(links)} |')
        if misses:
            message += ['', 'Showing up to 20 files and six line ranges per file. All lines are in the report artifact.']
    message += ['', f'Measured at `{report["head"][:12]}` · merge base `{report["base"][:12]}` · '
                f'[Run and full report]({url})']
    return '\n'.join(message)


def main():
    event = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())
    repo = os.environ['GITHUB_REPOSITORY']
    prefix = f'repos/{repo}'
    run = event.get('workflow_run')
    report = None
    if run:
        sha = run['head_sha']
        numbers = [pr['number'] for pr in run['pull_requests']]
        if not numbers:
            # GitHub can omit the PR association on fork runs.
            owner = run['head_repository']['owner']['login']
            query = urlencode({'state': 'open', 'head': owner + ':' + run['head_branch']})
            numbers = [pr['number'] for pr in api(f'{prefix}/pulls?{query}')
                       if pr['head']['sha'] == sha]
        if not numbers:
            return
        with tempfile.TemporaryDirectory() as folder:
            result = subprocess.run(['gh', 'run', 'download', str(run['id']), '--repo', repo,
                                     '--name', 'coverage-report', '--dir', folder])
            path = Path(folder) / 'report.json'
            if result.returncode == 0 and path.is_file() and not path.is_symlink() and path.stat().st_size <= 16_000_000:
                report = json.loads(path.read_text())
    else:
        sha = event['pull_request']['head']['sha']
        numbers = [event['number']]

    for number in numbers:
        pr = api(f'{prefix}/pulls/{number}')
        if pr['state'] != 'open' or pr['head']['sha'] != sha:
            continue
        if run and (pr['head']['repo']['id'] != run['head_repository']['id']
                    or pr['head']['ref'] != run['head_branch']):
            continue
        base = pr['base']['sha']
        marker = f'{MARKER}\n<!-- head={sha} base={base} -->'
        run_id = run['id'] if run else 0
        attempt = run['run_attempt'] if run else 0
        status = f'<!-- coverage-run={run_id}/{attempt} -->'
        url = f'https://github.com/{repo}/actions/runs/{run_id}'
        message = f'### Test coverage\n\nAwaiting measurements for `{sha[:12]}`.'
        if run:
            message = f'### Test coverage\n\n**Incomplete** · No complete report for `{sha[:12]}`. [Coverage run]({url})'
            if report:
                if report.get('pr') != number or report.get('head') != sha:
                    continue
                actual_base = api(f'{prefix}/compare/{base}...{sha}?per_page=1')['merge_base_commit']['sha']
                if report.get('base') != actual_base:
                    continue
                message = render(report, repo, url)
        comments = api(f'{prefix}/issues/{number}/comments?per_page=100', '--paginate', '--slurp')
        existing = next((c for page in comments for c in page if c['user']['login'] == 'github-actions[bot]'
                         and c['body'].startswith(MARKER)), None)
        if existing and existing['body'].startswith(marker):
            previous = re.search(r'<!-- coverage-run=(\d+)/(\d+) -->', existing['body'])
            if previous and tuple(map(int, previous.groups())) > (run_id, attempt):
                continue
        body = {'body': f'{marker}\n{status}\n{message}'}
        if existing:
            api(f'{prefix}/issues/comments/{existing["id"]}', '-X', 'PATCH', body=body)
        else:
            api(f'{prefix}/issues/{number}/comments', '-X', 'POST', body=body)


if __name__ == '__main__':
    main()
