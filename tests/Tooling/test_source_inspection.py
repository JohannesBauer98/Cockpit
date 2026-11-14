import json
from pathlib import Path
import tempfile
import unittest

from tools.cockpit_tools.verification import source_inspection as inspect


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
        self.assertNotEqual(inspect.format_arguments('%@'), inspect.format_arguments('%d'))

    def test_compatibility_surface_can_shrink_but_cannot_grow(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            model = root / 'src/macOS/AppInterface/FeatureModel.swift'
            baseline = root / 'tools/cockpit_tools/verification/compatibility-surface.json'
            model.parent.mkdir(parents=True)
            baseline.parent.mkdir(parents=True)
            baseline.write_text(json.dumps({'properties': ['document', 'oldCallback']}))
            model.write_text('package var document: Document\n')
            self.assertEqual(inspect.compatibility_errors(root), [])
            model.write_text('package var newCallback: (() -> Void)?\n')
            self.assertTrue(inspect.compatibility_errors(root))


if __name__ == '__main__':
    unittest.main()
