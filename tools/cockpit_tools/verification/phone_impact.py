"""Static inputs to PR selection for the CockpitPhoneUITests target."""
import re

# The suite uses two-space indentation. Only narrow a diff when all its
# remaining source can be accounted for. Overloads and unfamiliar layouts
# fall back to XCTest discovery.
METHOD = re.compile(
    r'^(?:  @[^\n]+\n)*  (?:private )?func (?P<name>\w+)\('
    r'(?:[^\n]*\{[^\n]*\}[ \t]*$|[^\n]*\n(?:^(?:    [^\n]*)?\n)*^  \}[ \t]*$)', re.M)
TEST_NAME = re.compile(r'\bfunc\s+(test\w+)\s*\(')
WORD = re.compile(r'\b\w+\b')
IDENTIFIER = re.compile(r'"([\w-]+(?:\.[\w-]+)+)"')
CONTROL = re.compile(r'\.accessibilityIdentifier\(\s*"([\w.-]+)"\s*\)')
VIEW = re.compile(
    r'^(?P<declaration>  (?:@ViewBuilder )?private var \w+: some View \{\n)'
    r'(?P<body>(?:(?:    [^\n]*)?\n)*)  \}$', re.M)


def changed_controls(before, after):
    """Return control IDs per edited view, only for isolated edits to labeled views."""
    if VIEW.sub(r'\g<declaration>  }', before) != VIEW.sub(r'\g<declaration>  }', after):
        return []
    controls = []
    for old, new in zip(VIEW.finditer(before), VIEW.finditer(after)):
        if old['body'] != new['body']:
            ids = set(CONTROL.findall(old['body'])) | set(CONTROL.findall(new['body']))
            if not ids:
                return []
            controls.append(ids)
    return controls


class TestSources:
    def __init__(self, sources):
        self.methods = {}
        self.structure = {}
        self.supported = True
        for path, source in sources.items():
            spans = list(METHOD.finditer(source))
            tests = [m['name'] for m in spans if m['name'].startswith('test')]
            if sorted(tests) != sorted(TEST_NAME.findall(source)):
                self.supported = False
            for match in spans:
                name = match['name']
                if name in self.methods:
                    self.supported = False
                self.methods[name] = match[0]
            remainder = METHOD.sub('', source)
            self.structure[path] = tuple(line for line in remainder.splitlines() if line.strip())

        self.tests = {name for name in self.methods if name.startswith('test')}
        self.references = {name: (set(WORD.findall(body)) & self.methods.keys()) - {name}
                           for name, body in self.methods.items()}
        self.identifiers = {}
        self.dependencies = {}
        for test in self.tests:
            dependencies = {test}
            pending = [test]
            while pending:
                for name in self.references[pending.pop()] - dependencies:
                    dependencies.add(name)
                    pending.append(name)
            self.dependencies[test] = dependencies
            self.identifiers[test] = {key for name in dependencies
                                      for key in IDENTIFIER.findall(self.methods[name])}

    def changed_tests(self, old):
        if not self.supported or not old.supported:
            return None
        # A new file can consist solely of test declarations and class scaffolding.
        wrapper = re.compile(r'\s*(?:import \w+|(?:final )?class \w+: XCTestCase \{|extension \w+ \{|\})\s*')
        for path in self.structure.keys() | old.structure.keys():
            before, after = old.structure.get(path), self.structure.get(path)
            if before != after:
                if before is not None and after is not None:
                    return None
                if any(not wrapper.fullmatch(line) for line in before or after or ()):
                    return None
        changed = {name for name in old.methods.keys() | self.methods.keys()
                   if old.methods.get(name) != self.methods.get(name)}
        helpers = changed - self.tests - old.tests
        # XCTest hooks, externally visible helpers and references in stored
        # properties can affect tests without a call in the test method.
        for snapshot in (old, self):
            outside = set(WORD.findall('\n'.join(line for lines in snapshot.structure.values() for line in lines)))
            affected = helpers & snapshot.methods.keys()
            while True:
                callers = {name for name, refs in snapshot.references.items()
                           if name not in snapshot.tests and refs & affected}
                if callers <= affected:
                    break
                affected.update(callers)
            if affected & outside or any('  private func ' not in snapshot.methods[name] for name in affected):
                return None
        return {test for test in self.tests if changed & (self.dependencies[test] | old.dependencies.get(test, set()))}
