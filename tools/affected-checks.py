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
    modules = json.loads((ROOT / 'factory/ownership.json').read_text())['modules']
    for module in modules:
        selected = set(filter(None, module['checks']['PP_CHECK_MODULES'].split(',')))
        views = module.get('view_checks', False)
        empty_gate = not selected and not views and module['risk'] != 'high' and module['id'] != 'docs.prose'
        if (not selected.issubset(ALL) or module['risk'] not in ('normal', 'high')
                or type(views) is not bool or empty_gate):
            raise ValueError(f"Invalid check policy for {module['id']}")
    return modules


def owner(path, modules):
    # A root '*' covers root files only; recursive catch-alls must be explicit.
    for module in modules:
        if any(fnmatch.fnmatchcase(path, pattern) and (pattern != '*' or '/' not in path)
               for pattern in module['paths']):
            return module
    raise ValueError(f'No owner for {path}')


def matches(path, patterns):
    return any(fnmatch.fnmatchcase(path, pattern) for pattern in patterns)


def plan(paths, full=False, package=False):
    policy = json.loads((ROOT / 'factory/ownership.json').read_text())['ci']
    paths = sorted(set(paths))
    # An absent/uncertain diff must never silently pass without verification.
    full = full or package or not paths
    modules, selected, views = ownership(), set(), False
    for path in paths:
        module = owner(path, modules)
        package = package or matches(path, policy['package_paths'])
        full = full or module['risk'] == 'high'
        selected.update(filter(None, module['checks']['PP_CHECK_MODULES'].split(',')))
        views = views or module.get('view_checks', False)
    if full or package:
        selected, views = set(ALL), True
    # Reverse dependencies: native rule/adapter changes also exercise app contracts.
    views = views or bool(selected)
    if not selected and not views:
        return {'include': []}
    # Module selection is runtime-only: build the common product once per runner.
    return {'include': [{'module': ','.join(m for m in ALL if m in selected),
                         'views': views, 'package': package}]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base')
    parser.add_argument('--full', action='store_true')
    parser.add_argument('--package', action='store_true', help='Require full checks and a release disk image')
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
    result = plan(paths, args.full, args.package)
    if args.matrix:
        print(json.dumps(result, separators=(',', ':')))
    else:
        selected = {m for item in result['include'] for m in item['module'].split(',')}
        print('PP_CHECK_MODULES=' + ','.join(m for m in ALL if m in selected))


if __name__ == '__main__':
    main()
