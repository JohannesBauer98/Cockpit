from pathlib import Path
import importlib.util
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('native_release', Path(__file__).resolve().parents[1] / 'tools/native_release.py')
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class ReleaseEvidenceTests(unittest.TestCase):
    def test_financial_matches_skips_and_verified_corrections_are_distinct(self):
        corpus = {'matched': 549, 'skipped': 1, 'corrected': 2, 'unsupported': 42, 'total': 594}
        result = release.summarize_pdf_corpus(corpus, 'proof')
        self.assertEqual((result['matched'], result['skipped'], result['corrected'], result['unsupported']), (549, 1, 2, 42))
        old = release.summarize_pdf_corpus({'matched': 547, 'total': 594}, 'old')
        self.assertEqual((old['skipped'], old['corrected'], old['unsupported']), (0, 0, 47))
        for update in ({'matched': 550}, {'skipped': -1}, {'corrected': True}, {'corrected': '2'},
                       {'corrected': 3}, {'unsupported': True}, {'total': 595}):
            with self.assertRaises(ValueError):
                release.summarize_pdf_corpus(dict(corpus, **update), 'invalid')

    def test_full_result_requires_consistent_nonempty_modules(self):
        log = 'Native checks passed: 20 (Core 4, IO 4, Persistence 4, Market data 4, Authentication 4, Private reference 0)'
        self.assertEqual(release.parse_native_checks(log)['total'], 20)
        for bad in (log.replace('20 (', '19 ('), log.replace('IO 4', 'IO 0'), 'Selected check modules: core\n' + log, log + '\n' + log, 'Build succeeded'):
            with self.assertRaises(ValueError):
                release.parse_native_checks(bad)

    def test_successful_process_alone_is_not_test_evidence(self):
        self.assertEqual(release.parse_view_checks('131 native view and CSV checks passed.'), 131)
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
            localization = root / 'native/Resources/en.lproj/Localizable.strings'
            localization.parent.mkdir(parents=True)
            swift.write_text('old')
            fixture.write_text('{}')
            localization.write_text('"File" = "File";')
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
            source_after = release.native_source_hash(root)
            localization.write_text('"File" = "Portfolio File";')
            self.assertNotEqual(source_after, release.native_source_hash(root))

    def test_symlinked_verification_input_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'reference').mkdir()
            (root / 'outside').write_text('external')
            (root / 'reference/fixture').symlink_to(root / 'outside')
            with self.assertRaises(ValueError):
                release.verification_inputs(root)
