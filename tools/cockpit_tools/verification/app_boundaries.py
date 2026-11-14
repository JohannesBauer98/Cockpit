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
LEGACY_BRIDGE_FEATURES = frozenset({
    'Accounts', 'Allocation', 'Bookings', 'Dashboards', 'Imports', 'Securities', 'Settings',
})
BRIDGE_FREE_TARGETS = frozenset({
    'DesktopPortfolioControls', 'FeatureAnalysis', 'FeatureCurrencies', 'FeaturePayments', 'FeaturePlanning',
})
FEATURE_DEPENDENCY_MAP = re.compile(r'^let desktopFeatureDependencies: \[String: \[Target\.Dependency\]\] = \[\n(.*?)^\]', re.M | re.S)
FEATURE_DEPENDENCY_ROW = re.compile(r'\s*"(\w+)": \[((?:"\w+"(?:, )?)*)\],\s*')


def imports(source: Path) -> set[str]:
    return set(SWIFT_IMPORT.findall(source.read_text()))


def feature_dependency_policy(feature, dependencies):
    if any(dep.startswith('Feature') or dep in {'CockpitApp', 'CockpitLauncher'} for dep in dependencies):
        raise ValueError(f'Feature dependency on a peer or shell: {feature}')
    if 'AppInterface' in dependencies and feature not in LEGACY_BRIDGE_FEATURES:
        raise ValueError(f'Feature must not depend on AppInterface: {feature}')


def validate_feature_declarations(root, names):
    """Read the literal feature table without invoking SwiftPM."""
    manifest = (root / 'Package.swift').read_text()
    match = FEATURE_DEPENDENCY_MAP.search(manifest)
    if not match:
        raise ValueError('Package.swift must declare a literal desktopFeatureDependencies table')
    declarations = {}
    for line in match[1].splitlines():
        if not line.strip() or line.lstrip().startswith('//'):
            continue
        row = FEATURE_DEPENDENCY_ROW.fullmatch(line)
        if not row or row[1] in declarations:
            raise ValueError(f'Invalid desktopFeatureDependencies row: {line.strip()}')
        dependencies = re.findall(r'"(\w+)"', row[2])
        if len(dependencies) != len(set(dependencies)):
            raise ValueError(f'Duplicate dependency in {row[1]}')
        declarations[row[1]] = set(dependencies)
    if set(declarations) != set(names):
        raise ValueError(f'Feature dependency declarations do not match sources: '
                         f'{", ".join(sorted(set(declarations) ^ set(names)))}')
    local_modules = set(re.findall(r'\.(?:target|executableTarget|systemLibrary)\(\s*name:\s*"(\w+)"', manifest))
    local_modules.update(re.findall(r'FeatureConfiguration\("(\w+)"', manifest))
    feature_root = root / 'src/macOS/CockpitApp/Features'
    for name, dependencies in declarations.items():
        feature_dependency_policy(name, dependencies)
        unknown = dependencies - local_modules
        if unknown:
            raise ValueError(f'{name} declares unknown package targets: {", ".join(sorted(unknown))}')
        imported = {module for source in (feature_root / name).rglob('*.swift') for module in imports(source)}
        missing = (imported & local_modules) - dependencies
        if missing:
            raise ValueError(f'{name} imports undeclared dependencies: {", ".join(sorted(missing))}')
    retired = LEGACY_BRIDGE_FEATURES - {name for name, deps in declarations.items()
                                        if 'AppInterface' in deps}
    if retired:
        raise ValueError(f'Remove migrated features from the AppInterface exceptions: {", ".join(sorted(retired))}')
    return declarations


def validate_target_boundaries(targets, feature_declarations=None):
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
    def dependencies(target):
        return {(item.get('byName') or item.get('target') or [None])[0] for item in target['dependencies']} - {None}

    def reachable(name):
        seen, queue = set(), list(dependencies(by_name[name]))
        while queue:
            module = queue.pop()
            if module not in seen:
                seen.add(module)
                if module in by_name:
                    queue.extend(dependencies(by_name[module]))
        return seen

    if feature_declarations is not None:
        actual = {name.removeprefix('Feature'): dependencies(target) for name, target in by_name.items()
                  if name.startswith('Feature')}
        if actual != feature_declarations:
            raise ValueError('SwiftPM feature dependencies differ from desktopFeatureDependencies')

    for name in by_name:
        if name.startswith('Feature'):
            feature_dependency_policy(name.removeprefix('Feature'), dependencies(by_name[name]))
            if any(module.startswith('Feature') or module in {'CockpitApp', 'CockpitLauncher'}
                   for module in reachable(name)):
                raise ValueError(f'Feature reaches a peer or shell through package dependencies: {name}')
        if name in BRIDGE_FREE_TARGETS and 'AppInterface' in reachable(name):
            raise ValueError(f'Invalid package dependency: {name} reaches AppInterface')
        if name in {'DesignSystem', 'DesktopComponents'}:
            forbidden = {module for module in reachable(name)
                         if module.startswith('Feature') or module in {'CockpitApp', 'CockpitLauncher'}}
            if name == 'DesignSystem':
                forbidden.update(reachable(name) & {'AppInterface', 'AppSession', 'DesktopComponents'})
            if forbidden:
                raise ValueError(f'Invalid package dependency: {name} reaches {", ".join(sorted(forbidden))}')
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
        pending.extend(dependencies(target))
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
    mac_modules = {'AppInterface', 'DesignSystem', 'DesktopComponents', 'DesktopPortfolioControls', 'CockpitApp', 'CockpitLauncher', 'PortfolioViewChecks'}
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
        if any(name.startswith('Feature') or name in {'CockpitApp', 'AppInterface', 'DesktopComponents', 'DesktopPortfolioControls', 'AppSession'} for name in imports(source)):
            raise ValueError(f'Shared layer imports a feature or shell: {source.relative_to(root)}')
    for source in (root / 'src/macOS/DesktopComponents').rglob('*.swift'):
        if any(name.startswith('Feature') or name == 'CockpitApp' for name in imports(source)):
            raise ValueError(f'Desktop component imports a feature or shell: {source.relative_to(root)}')
    for source in (root / 'src/macOS/DesktopComponents/PortfolioControls').rglob('*.swift'):
        if imports(source) & {'AppInterface', 'DesktopComponents'}:
            raise ValueError(f'Portfolio control depends on the legacy bridge: {source.relative_to(root)}')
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
        feature_declarations = validate_feature_declarations(ROOT, names)
        manifest = json.loads(subprocess.check_output(
            swiftpm_command('package', macos_sdk()) + ['dump-package'], env=swift_environment(), cwd=ROOT,
        ))
        validate_target_boundaries(manifest['targets'], feature_declarations)
        print(f'Validated {len(names)} Mac features and SwiftPM platform boundaries.')
    except ValueError as error:
        raise SystemExit(str(error))
