"""Inspect maintained source without building Swift, running tests or launching apps."""
import json
import re
from urllib.parse import unquote, urlsplit

from .. import ROOT
from . import app_boundaries, compatibility

LINK = re.compile(r'\[[^\]]*\]\((<[^>]+>|[^)\s]+)(?:\s+"[^"]*")?\)')
CODE_PATH = re.compile(r'\x60((?:src|tests|tools|docs|\.github)/[^\x60\s]+)\x60')
STRING = r'"(?:\\.|[^"\\])*"'
ENTRY = re.compile(rf'({STRING})\s*=\s*({STRING})\s*;')
TRIVIA = re.compile(r'(?:\s+|/\*[\s\S]*?\*/|//[^\n]*(?:\n|$))+')
# Cockpit templates use explicit widths and precision, but never the ambiguous
# space flag: in localized prose, "% and" and "% liegen" are literal percents.
FORMAT = re.compile(r'%%|%(?:(\d+)\$)?[-+#0]*(?:\d+)?(?:\.\d+)?(hh|ll|[hljztL])?([@diuoxXfFeEgGaAcCsSp])|%')


def maintained_guides(root):
    # Changelogs preserve historical names of removed commands.
    paths = {path for path in root.glob('*.md') if path.name != 'CHANGELOG.md'}
    for directory in ('docs', '.github', 'tools', 'src', 'tests'):
        for path in (root / directory).rglob('*.md'):
            relative = path.relative_to(root)
            if relative.parts[:2] == ('src', 'reference'):
                continue
            if directory in ('src', 'tests') and path.name not in ('AGENTS.md', 'README.md'):
                continue
            paths.add(path)
    return sorted(paths)


def documentation_errors(root):
    errors = []
    for guide in maintained_guides(root):
        source = guide.read_text()
        for match in LINK.finditer(source):
            value = match[1].strip('<>')
            parsed = urlsplit(value)
            if parsed.scheme or parsed.netloc or not parsed.path:
                continue
            path = (guide.parent / unquote(parsed.path)).resolve()
            if not path.exists():
                line = source.count('\n', 0, match.start()) + 1
                errors.append(f'{guide.relative_to(root)}:{line}: missing link target {value}')
        for match in CODE_PATH.finditer(source):
            value = match[1]
            if any(token in value for token in ('*', '<', '>', '{', '}', '...')):
                continue
            if not (root / value).exists() and not (guide.parent / value).exists():
                line = source.count('\n', 0, match.start()) + 1
                errors.append(f'{guide.relative_to(root)}:{line}: missing repository path {value}')
    return errors


def read_strings(path):
    source = path.read_text()
    position, entries = 0, {}
    while position < len(source):
        trivia = TRIVIA.match(source, position)
        if trivia:
            position = trivia.end()
            continue
        match = ENTRY.match(source, position)
        if not match:
            line = source.count('\n', 0, position) + 1
            raise ValueError(f'{path}:{line}: malformed strings entry')
        key, value = (json.loads(part) for part in match.groups())
        if key in entries:
            raise ValueError(f'{path}: duplicate localization key {key}')
        entries[key] = value
        position = match.end()
    return entries


def format_arguments(value, *, strict=False):
    slots, sequential = {}, 0
    uses_positions = set()
    for match in FORMAT.finditer(value):
        if match[0] == '%%':
            continue
        if match[0] == '%':
            if strict:
                raise ValueError('unescaped percent or unsupported format specifier')
            continue
        sequential += 1
        index = int(match[1]) if match[1] else sequential
        uses_positions.add(match[1] is not None)
        if strict and index == 0:
            raise ValueError('format argument positions start at 1')
        kind = (match[2] or '') + match[3]
        if index in slots and slots[index] != kind:
            raise ValueError(f'Inconsistent argument types in {value}')
        slots[index] = kind
    if strict and len(uses_positions) > 1:
        raise ValueError('mixed positional and sequential format arguments')
    return slots


def localization_errors(root):
    errors = []
    directory = root / 'src/Shared/App/AppContracts/Resources'
    for path in sorted(directory.glob('*.lproj/*.strings')):
        try:
            entries = read_strings(path)
        except ValueError as error:
            errors.append(str(error))
            continue
        for key, value in entries.items():
            try:
                expected = format_arguments(key)
                if expected and format_arguments(key, strict=True) != format_arguments(value, strict=True):
                    raise ValueError('format arguments differ')
            except ValueError as error:
                errors.append(f'{path.relative_to(root)}: {error} for {key}')
    return errors


def main():
    from ..generation import check_registry, pdf_registry, view_registry
    from ..reference import catalog
    errors = documentation_errors(ROOT) + localization_errors(ROOT) + compatibility.errors(ROOT)
    try:
        names = app_boundaries.validate()
        app_boundaries.validate_feature_declarations(ROOT, names)
    except ValueError as error:
        errors.append(str(error))
        names = []
    for generator in (check_registry, pdf_registry, view_registry, catalog):
        try:
            generator.generate(check=True)
        except (SystemExit, ValueError) as error:
            errors.append(str(error))
    if errors:
        raise SystemExit('\n'.join(errors))
    print(f'Source inspection: {len(names)} features, guides, localizations and registries. '
          'SwiftPM manifest evaluation, builds and tests were not run.')
