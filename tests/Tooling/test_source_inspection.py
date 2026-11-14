import json
from pathlib import Path
import tempfile
import unittest

from tools.cockpit_tools.verification import compatibility, source_inspection as inspect


class SourceInspectionTests(unittest.TestCase):
    def test_guides_resolve_local_and_root_paths_but_skip_historical_evidence(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'docs').mkdir()
            (root / 'tools').mkdir()
            (root / 'tools/dev.py').write_text('')
            (root / 'docs/guide.md').write_text('Guide')
            (root / 'README.md').write_text(
                '[guide](docs/guide.md#section)\n[missing](docs/missing.md)\n'
                '\u0060tools/dev.py\u0060 and \u0060tests/missing.swift\u0060\n[web](https://example.invalid/)\n')
            history = root / 'src/reference/cases/old'
            history.mkdir(parents=True)
            (history / 'README.md').write_text('[old](removed-source.xml)')
            errors = inspect.documentation_errors(root)
            self.assertEqual(len(errors), 2)
            self.assertTrue(any('docs/missing.md' in message for message in errors))
            self.assertTrue(any('tests/missing.swift' in message for message in errors))

    def test_strings_preserve_escapes_and_reject_duplicates_and_trailing_garbage(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / 'Localizable.strings'
            path.write_text('/* note */\n"URL" = "https://example.invalid/";\n"Line" = "a\\nb";')
            self.assertEqual(inspect.read_strings(path)['Line'], 'a\nb')
            path.write_text('"same" = "one"; "same" = "two";')
            with self.assertRaisesRegex(ValueError, 'duplicate'):
                inspect.read_strings(path)
            path.write_text('"key" = "value"; broken')
            with self.assertRaisesRegex(ValueError, 'malformed'):
                inspect.read_strings(path)

    def test_reordered_format_arguments_keep_their_types(self):
        self.assertEqual(inspect.format_arguments('%@ / %lld'), {1: '@', 2: 'lld'})
        self.assertEqual(inspect.format_arguments('%2$lld / %1$@'), {1: '@', 2: 'lld'})
        self.assertEqual(inspect.format_arguments('100%%'), {})
        self.assertEqual(inspect.format_arguments('100% and 100 % liegen'), {})
        self.assertEqual(inspect.format_arguments('%%%d', strict=True), {1: 'd'})
        self.assertNotEqual(inspect.format_arguments('%@'), inspect.format_arguments('%d'))

    def test_localizations_allow_literal_percent_but_reject_wrong_argument(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            table = root / 'src/Shared/App/AppContracts/Resources/de.lproj/Localizable.strings'
            table.parent.mkdir(parents=True)
            plain = '"Up to 100% and more" = "Bis 100 %";\n'
            key = '%@ of %lld: 100%%'
            for translation in ('%2$lld von %1$@: 100 %%', '%@ von %lld: 100 Prozent'):
                with self.subTest(translation=translation):
                    table.write_text(plain + f'"{key}" = "{translation}";')
                    self.assertEqual(inspect.localization_errors(root), [])
            for translation, error in (
                ('%2$d von %1$@: 100 %%', 'format arguments differ'),
                ('%2$lld von %1$@: 100 %', 'unescaped percent'),
                ('%1$@ von %lld: 100 %%', 'mixed positional and sequential'),
            ):
                with self.subTest(translation=translation):
                    table.write_text(plain + f'"{key}" = "{translation}";')
                    errors = inspect.localization_errors(root)
                    self.assertEqual(len(errors), 1)
                    self.assertIn(error, errors[0])
            table.write_text('"%@ of 100%" = "%@ von 100 %%";')
            self.assertIn('unescaped percent', inspect.localization_errors(root)[0])

    def test_compatibility_detects_class_attributes_and_named_setters(self):
        original = '''@available(macOS 14.0, *) @MainActor open class FeatureModel {
  package var amount: Int {
    get { 0 }
  }
}
'''
        wrapped = original.replace(' @MainActor open', '\n@MainActor\nopen')
        signatures = compatibility.declaration_surface(original)
        self.assertEqual(signatures, compatibility.declaration_surface(wrapped))
        self.assertNotEqual(signatures, compatibility.declaration_surface(wrapped.replace('@MainActor\n', '')))
        named_setter = wrapped.replace('get { 0 }', 'get { 0 }\n    set(newAmount) { save(newAmount) }')
        self.assertIn('package var amount : Int { get set }', compatibility.declaration_surface(named_setter))
        self.assertNotEqual(signatures, compatibility.declaration_surface(named_setter))
        self.assertEqual(compatibility.declaration_surface(named_setter),
                         compatibility.declaration_surface(named_setter.replace('set(newAmount)', 'set')))
        implicit_getter = wrapped.replace('get { 0 }', 'compute()\n    set(value) { save(value) }\n    return 0')
        self.assertIn('package var amount : Int', compatibility.declaration_surface(implicit_getter))

    def test_compatibility_records_methods_types_and_extensions(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            model = root / 'src/macOS/AppInterface/FeatureModel.swift'
            baseline = root / 'tools/cockpit_tools/verification/compatibility-surface.json'
            model.parent.mkdir(parents=True)
            baseline.parent.mkdir(parents=True)
            original = '''@MainActor open class FeatureModel {
  package var document: Document
  @discardableResult
  package func prepare(
    from date: Date? = nil
  ) throws -> Report
  { Report(date) }
}
'''
            signatures = compatibility.declaration_surface(original)
            baseline.write_text(json.dumps({'declarations': sorted(signatures)}))
            model.write_text(original.replace('Report(date)', 'newReport(date)'))
            self.assertEqual(compatibility.errors(root), [])
            for before, after in [('-> Report', '-> String'), ('var document: Document', 'var document: Int'),
                                  ('  package var document: Document\n', ''), ('  package var document: Document',
                                   '  package var document: Document\n  package func newMethod() {}')]:
                with self.subTest(after=after):
                    model.write_text(original.replace(before, after))
                    self.assertTrue(compatibility.errors(root))
            model.write_text(original)
            (model.parent / 'Extension.swift').write_text('extension AppInterface.FeatureModel { func other() {} }')
            self.assertTrue(any('extensions' in message for message in compatibility.errors(root)))


if __name__ == '__main__':
    unittest.main()
