"""Small, independently testable rules for recording a native release."""
from pathlib import Path
import hashlib
import re

PACKAGE_DIRECTORIES = ('Shared', 'macOS', 'iOS', 'Checks', 'Tests', 'CLI', 'Support', 'ThirdParty')


def package_files(root: Path) -> list[Path]:
    paths = [root / 'Package.swift']
    for directory in PACKAGE_DIRECTORIES:
        paths.extend((root / directory).rglob('*'))
    return paths


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def native_source_hash(root: Path) -> str:
    digest = hashlib.sha256()
    for path in sorted(package_files(root)):
        relative = path.relative_to(root)
        if path.is_file() and not any(part.startswith('.') for part in relative.parts) and (
            path.suffix == '.swift'
            or path.name in ('module.modulemap', 'shim.h')
            or 'Resources' in relative.parts
        ):
            digest.update(str(relative).encode() + b'\0' + path.read_bytes() + b'\0')
    return digest.hexdigest()


def verification_inputs(root: Path) -> dict[str, str]:
    """Track tests and fixtures too, so changing evidence during a run invalidates it."""
    paths = [root / 'README.md', root / 'AGENTS.md', *package_files(root)]
    for directory in ('reference', 'tools', 'docs', 'factory'):
        paths.extend((root / directory).rglob('*'))
    result = {}
    for path in sorted(paths):
        relative = path.relative_to(root)
        if not path.is_file() or any(part.startswith('.') or part == '__pycache__' for part in relative.parts):
            continue
        if (relative.as_posix() == 'reference/native-checkpoint.json'
            or relative.as_posix().startswith('reference/cases/evidence/checkpoint/')
            or path.suffix == '.pyc'):
            continue
        if path.is_symlink():
            raise ValueError('Verification input cannot be a symbolic link: ' + str(relative))
        result[str(relative)] = sha256(path)
    return result


def parse_native_checks(log: str) -> dict[str, int]:
    if 'Selected check modules:' in log or 'Selected check suites:' in log:
        raise ValueError('A release requires a full check run.')
    matches = re.findall(
        r'Native checks passed: (\d+) \(Core (\d+), IO (\d+), Persistence (\d+), Market data (\d+), Authentication (\d+), Private reference (\d+)\)', log)
    if len(matches) != 1:
        raise ValueError('Expected one summary from the full native check suite.')
    values = list(map(int, matches[0]))
    if values[0] != sum(values[1:]) or any(value <= 0 for value in values[1:6]):
        raise ValueError('Native check counts are incomplete or inconsistent.')
    return dict(zip(('total', 'core', 'xmlAndImports', 'sqlite', 'marketData', 'authentication', 'privateOriginalComparisons'), values))


def parse_view_checks(log: str) -> int:
    if 'Selected view check suites:' in log:
        raise ValueError('A release requires the full view check suite.')
    matches = re.findall(r'(\d+) native view and CSV checks passed\.', log)
    if len(matches) != 1 or int(matches[0]) <= 0:
        raise ValueError('Expected one summary from the view check suite.')
    return int(matches[0])


def summarize_pdf_corpus(corpus: dict, report_hash: str) -> dict:
    """Keep original financial matches, deliberate skips and verified corrections distinct."""
    matched, total = corpus['matched'], corpus['total']
    skipped = corpus.get('skipped', 0)
    corrected = corpus.get('corrected', 0)
    counts = (matched, skipped, corrected, total)
    if any(type(value) is not int or value < 0 for value in counts):
        raise ValueError('PDF check counts are inconsistent.')
    supported = matched + skipped + corrected
    unsupported = corpus.get('unsupported', total - supported)
    if type(unsupported) is not int or unsupported < 0 or supported + unsupported != total:
        raise ValueError('PDF check counts are inconsistent.')
    return {'matched': matched, 'skipped': skipped, 'corrected': corrected, 'unsupported': unsupported, 'total': total,
            'mismatchesAmongAccepted': 0, 'reportSha256': report_hash}
