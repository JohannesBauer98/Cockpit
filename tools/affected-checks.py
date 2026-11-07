#!/usr/bin/env python3
"""Resolve changed paths to owners and a conservative CI matrix."""
import argparse
import fnmatch
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ALL = ['core', 'io', 'persistence', 'market', 'authentication', 'private']


def ownership():
    return json.loads((ROOT / 'factory/ownership.json').read_text())['modules']


def owner(path, modules):
    # A root '*' covers root files only; recursive catch-alls must be explicit.
    for module in modules:
        if any(fnmatch.fnmatchcase(path, pattern) and (pattern != '*' or '/' not in path)
               for pattern in module['paths']):
            return module
    raise ValueError(f'No owner for {path}')


def plan(paths, full=False):
    modules, selected, views = ownership(), set(), False
    for path in paths:
        module = owner(path, modules)
        full = full or module['risk'] == 'high'
        selected.update(module['checks']['PP_CHECK_MODULES'].split(','))
        views = views or module.get('view_checks', False)
    if full:
        selected, views = set(ALL), True
    if not selected:
        return {'include': []}
    # Full runs stay integrated for release count verification and packaging.
    if full:
        return {'include': [{'module': ','.join(ALL), 'views': True, 'package': True}]}
    return {'include': [dict(module=m, views=views and i == 0, package=False)
                        for i, m in enumerate(ALL) if m in selected]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base')
    parser.add_argument('--full', action='store_true')
    parser.add_argument('--matrix', action='store_true')
    parser.add_argument('--validate', action='store_true')
    parser.add_argument('paths', nargs='*')
    args = parser.parse_args()
    if args.validate:
        paths = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
        modules = ownership()
        for path in filter(None, paths):
            owner(path, modules)
        print('All tracked paths have owners.')
        return
    paths = args.paths
    if not paths:
        command = ['git', 'diff', '--no-renames', '--name-only', '-z']
        if args.base:
            command += [f'{args.base}...HEAD']
        paths = list(filter(None, subprocess.check_output(command, cwd=ROOT).decode().split('\0')))
        if not args.base:
            for command in (['git', 'diff', '--cached', '--no-renames', '--name-only', '-z'],
                            ['git', 'ls-files', '--others', '--exclude-standard', '-z']):
                paths += list(filter(None, subprocess.check_output(command, cwd=ROOT).decode().split('\0')))
    result = plan(paths, args.full)
    if args.matrix:
        print(json.dumps(result, separators=(',', ':')))
    else:
        selected = {m for item in result['include'] for m in item['module'].split(',')}
        print('PP_CHECK_MODULES=' + ','.join(m for m in ALL if m in selected))


if __name__ == '__main__':
    main()
