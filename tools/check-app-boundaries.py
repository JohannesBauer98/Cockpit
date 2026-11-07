#!/usr/bin/env python3
"""Check independently discoverable feature targets and shared application boundaries."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def validate(root=ROOT):
    app = root / 'native/Sources/VermoegenApp'
    features = app / 'Features'
    names = []
    for feature in sorted(features.iterdir()):
        if not feature.is_dir() or not list(feature.rglob('*.swift')):
            continue
        if not re.fullmatch(r'[A-Z][A-Za-z0-9]*', feature.name):
            raise ValueError(f'Invalid feature module name: {feature.name}')
        names.append(feature.name)
        for directory in ['State', 'Views']:
            if not list((feature / directory).rglob('*.swift')):
                raise ValueError(f'{feature.name} lacks {directory} sources')
        if not (feature / 'AGENTS.md').is_file():
            raise ValueError(f'{feature.name} lacks an ownership guide')
        for source in feature.rglob('*.swift'):
            imports = re.findall(r'^import (\w+)', source.read_text(), re.M)
            if any(name.startswith('Feature') or name == 'VermoegenApp' for name in imports):
                raise ValueError(f'Feature imports a peer or shell: {source.relative_to(root)}')
            if 'State' in source.relative_to(feature).parts and any(name in ['SwiftUI', 'AppKit'] for name in imports):
                raise ValueError(f'Feature state imports UI: {source.relative_to(root)}')
    if not names or len({name.lower() for name in names}) != len(names):
        raise ValueError('Feature names must be nonempty and case-insensitively unique')
    for directory in [app / 'DesignSystem', root / 'native/Modules/App']:
        for source in directory.rglob('*.swift'):
            if re.search(r'^import (?:Feature\w+|VermoegenApp)\b', source.read_text(), re.M):
                raise ValueError(f'Shared layer imports a feature or shell: {source.relative_to(root)}')
    if len((app / 'AppShell/AppModel.swift').read_text().splitlines()) >= 200:
        raise ValueError('AppModel must remain a small composition root below 200 lines')
    return names


if __name__ == '__main__':
    try:
        print(f'Validated {len(validate())} independent application features.')
    except ValueError as error:
        raise SystemExit(str(error))
