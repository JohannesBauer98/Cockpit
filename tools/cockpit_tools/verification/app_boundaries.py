"""Check independently discoverable feature targets and shared application boundaries."""
import json
import re
import subprocess
from pathlib import Path

from .. import ROOT
from ..toolchain import macos_sdk, swift_environment, swiftpm_command

SWIFT_IMPORT = re.compile(
    r'^[ 	]*(?:@\w+\s+)*import\s+'
    r'(?:(?:typealias|struct|class|enum|protocol|var|let|func)\s+)?(\w+)',
    re.M,
)


def imports(source: Path) -> set[str]:
    return set(SWIFT_IMPORT.findall(source.read_text()))


def validate_target_boundaries(targets):
    """Reject platform edges even if no source file imports the dependency yet."""
    def scope(target):
        parts = Path(target.get('path') or '').parts
        if len(parts) >= 2 and parts[0] == 'src':
            return parts[1]
        if len(parts) >= 2 and parts[:2] == ('tests', 'macOS'):
            return 'macOS'
        return parts[0] if parts else ''

    scopes = {target['name']: scope(target) for target in targets}
    # The affected-check planner omits PortfolioChecks for app-only changes.
    # Keep that optimization sound if a future target adds an indirect edge.
    by_name = {target['name']: target for target in targets}
    pending, visited = ['PortfolioChecks'], set()
    while pending:
        name = pending.pop()
        if name in visited or name not in by_name:
            continue
        visited.add(name)
        target = by_name[name]
        path = target.get('path') or ''
        if path.startswith(('src/macOS/', 'src/iOS/', 'src/Shared/App/', 'tests/macOS/')):
            raise ValueError(f'Domain checks depend on app code: PortfolioChecks -> {name}')
        pending.extend((dependency.get('byName') or dependency.get('target') or [None])[0]
                       for dependency in target['dependencies'])
    allowed = {'Shared': {'Shared'}, 'macOS': {'Shared', 'macOS'}, 'iOS': {'Shared', 'iOS'}}
    for target in targets:
        name = target['name']
        scope = scopes[name]
        for dependency in target['dependencies']:
            module = (dependency.get('byName') or dependency.get('target') or [None])[0]
            if module not in scopes or scope not in allowed:
                continue
            if name == 'PortfolioViewChecks' and module == 'ReferenceCases':
                continue
            if scopes[module] not in allowed[scope]:
                raise ValueError(f'Invalid platform dependency: {name} ({scope}) -> {module} ({scopes[module]})')


def validate(root=ROOT):
    app = root / 'src/macOS/CockpitApp'
    features = app / 'Features'
    portable = root / 'src/Shared/App/FeatureState'
    presentation = root / 'src/Shared/App/AppPresentation'
    shared = root / 'src/Shared'
    phone = root / 'src/iOS/CockpitPhoneUI'
    names = []
    for feature in sorted(features.iterdir()):
        if not feature.is_dir() or not list(feature.rglob('*.swift')):
            continue
        if not re.fullmatch(r'[A-Z][A-Za-z0-9]*', feature.name):
            raise ValueError(f'Invalid feature module name: {feature.name}')
        names.append(feature.name)
        if not list((feature / 'Views').rglob('*.swift')):
            raise ValueError(f'{feature.name} lacks Views sources')
        if not any(folder.exists() and any(folder.rglob('*.swift'))
                   for folder in (feature / 'State', portable / feature.name, presentation / feature.name)):
            raise ValueError(f'{feature.name} lacks local or portable State sources')
        if not (feature / 'AGENTS.md').is_file():
            raise ValueError(f'{feature.name} lacks an ownership guide')
        for source in feature.rglob('*.swift'):
            modules = imports(source)
            if any(name.startswith('Feature') or name == 'CockpitApp' for name in modules):
                raise ValueError(f'Feature imports a peer or shell: {source.relative_to(root)}')
            if 'State' in source.relative_to(feature).parts and modules.intersection({'SwiftUI', 'AppKit', 'UIKit'}):
                raise ValueError(f'Feature state imports UI: {source.relative_to(root)}')
    if not names or len({name.lower() for name in names}) != len(names):
        raise ValueError('Feature names must be nonempty and case-insensitively unique')
    mac_modules = {'AppInterface', 'DesignSystem', 'DesktopComponents', 'CockpitApp', 'CockpitLauncher', 'PortfolioViewChecks'}
    phone_modules = {'CockpitPhoneUI', 'CockpitPhonePreview'}
    for directory, forbidden, reject_features in [
        (shared, mac_modules | phone_modules, True),
        (phone, mac_modules, True),
        (root / 'src/macOS', phone_modules, False),
    ]:
        for source in directory.rglob('*.swift'):
            modules = imports(source)
            if modules & forbidden or (reject_features and any(name.startswith('Feature') for name in modules)):
                raise ValueError(f'Invalid platform dependency: {source.relative_to(root)}')
    for source in (app / 'DesignSystem').rglob('*.swift'):
        if any(name.startswith('Feature') or name in {'CockpitApp', 'AppInterface', 'DesktopComponents', 'AppSession'} for name in imports(source)):
            raise ValueError(f'Shared layer imports a feature or shell: {source.relative_to(root)}')
    for source in (root / 'src/macOS/DesktopComponents').rglob('*.swift'):
        if any(name.startswith('Feature') or name == 'CockpitApp' for name in imports(source)):
            raise ValueError(f'Desktop component imports a feature or shell: {source.relative_to(root)}')
    for directory, forbidden in [
        (portable, {'AppKit', 'UIKit', 'SwiftUI'}),
        (shared / 'App/AppSession', {'AppKit', 'UIKit', 'SwiftUI'}),
        (presentation, {'AppKit', 'UIKit'}),
    ]:
        for source in directory.rglob('*.swift'):
            if imports(source) & forbidden:
                raise ValueError(f'Invalid platform dependency: {source.relative_to(root)}')
    if len((app / 'AppShell/AppModel.swift').read_text().splitlines()) >= 200:
        raise ValueError('AppModel must remain a small composition root below 200 lines')
    phone_model = phone / 'AppShell/PhoneModel.swift'
    if phone_model.is_file() and len(phone_model.read_text().splitlines()) >= 200:
        raise ValueError('PhoneModel must remain a small composition root below 200 lines')
    return names


def main() -> None:
    try:
        names = validate()
        manifest = json.loads(subprocess.check_output(
            swiftpm_command('package', macos_sdk()) + ['dump-package'], env=swift_environment(), cwd=ROOT,
        ))
        validate_target_boundaries(manifest['targets'])
        print(f'Validated {len(names)} Mac features and SwiftPM platform boundaries.')
    except ValueError as error:
        raise SystemExit(str(error))
