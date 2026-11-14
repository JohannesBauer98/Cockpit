"""Source snapshots of the legacy FeatureModel declaration surface."""
import json
import re

# Keep strings (including default arguments) intact and skip comments. The bridge
# keeps one declaration per line; SwiftPM builds remain the type checker.
TOKEN = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\n|\w+|[^\s]')
DECLARATIONS = {'var', 'let', 'func', 'init', 'subscript', 'typealias', 'class', 'struct', 'enum', 'protocol'}
ACCESSORS = {'get', 'set', '_read', '_modify'}
CLASS_MODIFIERS = {'public', 'open', 'package', 'internal', 'fileprivate', 'private', 'final', 'nonisolated'}


def tokens(source):
    return [part for part in TOKEN.findall(source) if not part.startswith(('//', '/*'))]


def previous_token(parts, index):
    index -= 1
    while index >= 0 and parts[index] == '\n':
        index -= 1
    return index


def class_header_start(parts, start):
    # Swift allows attributes and modifiers on lines before the class keyword.
    while (index := previous_token(parts, start)) >= 0:
        if parts[index] in CLASS_MODIFIERS:
            start = index
            continue
        if parts[index] == ')':
            depth = 1
            while depth and index > 0:
                index -= 1
                depth += (parts[index] == ')') - (parts[index] == '(')
            index = previous_token(parts, index)
        if index < 0 or not parts[index].isidentifier():
            break
        prefix = previous_token(parts, index)
        while prefix >= 0 and parts[prefix] == '.':
            prefix = previous_token(parts, previous_token(parts, prefix))
        if prefix < 0 or parts[prefix] != '@':
            break
        start = prefix
    return start


def property_accessors(body):
    # An explicit accessor block starts with its first accessor; do not mistake
    # calls like `set(value) { ... }` inside an implicit getter for a setter.
    accessors, depth = set(), 0
    for index, part in enumerate(body):
        if depth == 0 and part in ACCESSORS:
            following = index + 1
            if part == 'set' and body[following:following + 1] == ['(']:
                if following + 2 < len(body) and body[following + 2] == ')':
                    following += 3
            if body[following:following + 1] == ['{']:
                accessors.add(part)
        if index == 0 and not accessors:
            break
        depth += (part == '{') - (part == '}')
    return accessors


def declaration_surface(source):
    parts = tokens(source)
    start = next((i for i in range(len(parts) - 1) if parts[i:i + 2] == ['class', 'FeatureModel']), None)
    if start is None:
        raise ValueError('Cannot locate the FeatureModel declaration')
    opening = parts.index('{', start)
    prefix = class_header_start(parts, start)
    signatures = {' '.join(part for part in parts[prefix:opening] if part != '\n')}
    index = opening + 1
    while index < len(parts) and parts[index] != '}':
        if parts[index] == '\n':
            index += 1
            continue
        header, parens = [], 0
        while index < len(parts):
            part = parts[index]
            if parens == 0 and part in ('{', '}', ';'):
                break
            if part == '\n':
                following = index + 1
                while following < len(parts) and parts[following] == '\n':
                    following += 1
                if parens == 0 and header and DECLARATIONS.intersection(header) and header[-1] not in (':', ',', '=') and (
                    following >= len(parts) or parts[following] not in ('{', '-', 'where', 'async', 'throws', 'rethrows')
                ):
                    break
            else:
                parens += (part in ('(', '[')) - (part in (')', ']'))
                header.append(part)
            index += 1
        accessors = set()
        if index < len(parts) and parts[index] == '{':
            index += 1
            body_start = index
            depth = 1
            while index < len(parts) and depth:
                part = parts[index]
                depth += (part == '{') - (part == '}')
                index += 1
            if {'let', 'var'}.intersection(header):
                accessors = property_accessors([part for part in parts[body_start:index - 1] if part != '\n'])
        if DECLARATIONS.intersection(header):
            signature = ' '.join(header)
            if accessors:
                signature += ' { ' + ' '.join(sorted(accessors)) + ' }'
            signatures.add(signature)
        if index < len(parts) and parts[index] == ';':
            index += 1
    return signatures


def errors(root):
    model = root / 'src/macOS/AppInterface/FeatureModel.swift'
    if not model.is_file():
        return ['Cannot locate the FeatureModel source']
    baseline = root / 'tools/cockpit_tools/verification/compatibility-surface.json'
    allowed = set(json.loads(baseline.read_text())['declarations'])
    actual = declaration_surface(model.read_text())
    messages = [f'FeatureModel declaration added or changed: {signature}' for signature in sorted(actual - allowed)]
    messages.extend(f'Remove retired FeatureModel declaration from baseline: {signature}'
                    for signature in sorted(allowed - actual))
    for source in (root / 'src').rglob('*.swift'):
        code = source.read_text()
        if 'FeatureModel' in code and 'extension' in code:
            compact = ' '.join(part for part in tokens(code) if part != '\n')
            if re.search(r'\bextension (?:AppInterface \. )?FeatureModel\b', compact):
                messages.append(f'Keep FeatureModel out of extensions: {source.relative_to(root)}')
    return messages
