from pathlib import Path
import importlib.util
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('native_release', Path(__file__).resolve().parents[1] / 'tools/native_release.py')
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class ReleaseEvidenceTests(unittest.TestCase):
    def test_full_result_requires_consistent_nonempty_modules(self):
        log = 'Native Prüfungen bestanden: 20 (Kern 4, XML 4, Datenbank 4, Kurse 4, Anmeldung 4, private Referenz 0)'
        self.assertEqual(release.parse_native_checks(log)['total'], 20)
        for bad in (log.replace('20 (', '19 ('), log.replace('XML 4', 'XML 0'), 'Ausgewählte Prüfmodule: core\n' + log, log + '\n' + log, 'Build succeeded'):
            with self.assertRaises(ValueError):
                release.parse_native_checks(bad)

    def test_successful_process_alone_is_not_test_evidence(self):
        self.assertEqual(release.parse_view_checks('131 native Ansichts- und CSV-Prüfungen bestanden.'), 131)
        self.assertEqual(release.parse_factory_tests('Ran 6 tests in 0.001s\n\nOK\n'), 6)
        for parse, log in ((release.parse_view_checks, 'Build complete'), (release.parse_factory_tests, 'Ran 6 tests in 0.001s\nFAILED'), (release.parse_factory_tests, 'Ran 0 tests in 0s\nOK')):
            with self.assertRaises(ValueError):
                parse(log)

    def test_fixture_and_source_changes_invalidate_run_but_private_work_is_excluded(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('native', 'reference', 'tools', 'factory', '.local'):
                (root / name).mkdir()
            swift = root / 'native/App.swift'
            fixture = root / 'reference/test.json'
            swift.write_text('old')
            fixture.write_text('{}')
            before = release.verification_inputs(root)
            source_before = release.native_source_hash(root)
            (root / '.local/private.xml').write_text('private')
            (root / 'reference/native-checkpoint.json').write_text('{}')
            self.assertEqual(before, release.verification_inputs(root))
            fixture.write_text('{"changed":true}')
            self.assertNotEqual(before, release.verification_inputs(root))
            self.assertEqual(source_before, release.native_source_hash(root))
            swift.write_text('new')
            self.assertNotEqual(source_before, release.native_source_hash(root))

    def test_symlinked_verification_input_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'reference').mkdir()
            (root / 'outside').write_text('external')
            (root / 'reference/fixture').symlink_to(root / 'outside')
            with self.assertRaises(ValueError):
                release.verification_inputs(root)
