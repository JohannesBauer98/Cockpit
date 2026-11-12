"""Check manifest lookup, preserved migration bytes and isolated case creation."""
import hashlib
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

from reference_cases import ReferenceCase, reference_url, reference_glob

ROOT=Path(__file__).resolve().parents[1]


def load(name):
    spec=importlib.util.spec_from_file_location(name, ROOT/'tools'/(name+'.py'))
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module


class ReferenceTests(unittest.TestCase):
    def test_logical_case_and_legacy_label_agree(self):
        case=ReferenceCase('pdf/comdirect')
        self.assertEqual(case.file('input/comdirect-Kauf02'),reference_url('importers/comdirect-Kauf02.txt'))
        self.assertTrue(case.file('input/comdirect-Kauf02').is_file())

    def test_relocated_root_preserves_prefixed_fixture_labels(self):
        for prefix in ('', 'reference/', 'src/reference/'):
            self.assertEqual(reference_url(prefix+'synthetic.xml'), ROOT/'src/reference/synthetic.xml')
            self.assertEqual(reference_url(prefix+'importers/comdirect-Kauf02.txt'),
                             ReferenceCase('pdf/comdirect').file('input/comdirect-Kauf02'))

    def test_glob_preserves_upstream_labels(self):
        files=reference_glob('importers','comdirect-*.txt')
        self.assertGreater(len(files),10)
        self.assertTrue(all(path.name.startswith('comdirect-') for path in files))

    def test_corpus_subdirectory_resolves_without_a_flat_reference_root(self):
        self.assertEqual(reference_url('traderepublic-complete/fixtures'),
                         ReferenceCase('pdf/traderepublic-complete').directory/'fixtures')
        with self.assertRaises(KeyError):reference_url('importers')

    def test_shared_trade_republic_inputs_preserve_legacy_labels(self):
        complete=ReferenceCase('pdf/traderepublic-complete')
        for legacy,name in (
            ('importers/traderepublic-Kauf23.txt','Kauf23'),
            ('importers/traderepublic-Zinsabrechnung03.txt','Zinsabrechnung03'),
            ('import-rejections/traderepublic-Dividende19.txt','Dividende19'),
        ):
            self.assertEqual(reference_url(legacy),complete.file('input/fixtures/'+name))
        self.assertEqual(len(list((complete.directory/'fixtures').glob('*.txt'))),248)

    def test_migration_revisions_pin_original_and_current_bytes(self):
        import io
        import tarfile
        from unittest.mock import patch
        migration=load('migrate-reference')
        original=b'original runner'
        revised=b'relocated runner'
        archive=io.BytesIO()
        with tarfile.open(fileobj=archive,mode='w') as tar:
            member=tarfile.TarInfo('reference/runner.py')
            member.size=len(original)
            tar.addfile(member,io.BytesIO(original))
        with tempfile.TemporaryDirectory() as temporary:
            migration.ROOT=Path(temporary)
            (migration.ROOT/'runner.py').write_bytes(revised)
            plan={'source_commit':'snapshot','moves':{'reference/runner.py':'runner.py'}}
            with patch.object(migration.subprocess,'check_output',return_value=archive.getvalue()):
                with self.assertRaises(SystemExit):migration.verify(plan)
                revision={'sourceSha256':hashlib.sha256(original).hexdigest(),
                          'targetSha256':hashlib.sha256(revised).hexdigest()}
                plan['revisions']={'reference/runner.py':revision}
                migration.verify(plan)
                for field in ('sourceSha256','targetSha256'):
                    plan['revisions']={'reference/runner.py':dict(revision,**{field:'0'*64})}
                    with self.assertRaises(SystemExit):migration.verify(plan)

    def test_invalid_case_cannot_escape_reference_root(self):
        with self.assertRaises(ValueError):ReferenceCase('../../outside')

    def test_unknown_label_fails(self):
        with self.assertRaises(KeyError):reference_url('unknown-input.txt')

    def test_catalog_consistency(self):
        load('generate-reference-catalog').generate(check=True)

    def test_case_template_is_self_contained(self):
        import shutil
        creator=load('new')
        with tempfile.TemporaryDirectory() as temporary:
            creator.ROOT=Path(temporary)
            shutil.copytree(ROOT/'factory/templates/case',creator.ROOT/'factory/templates/case')
            target=creator.create('case','payments/example','core','core.paymentsboundary')
            spec=json.loads((target/'case.json').read_text())
            self.assertEqual(spec['id'],'payments/example')
            self.assertEqual(set(spec['files'].values()),{'input.xml','AGENTS.md'})
            for file,sha in spec['sha256'].items():
                self.assertEqual(sha,hashlib.sha256((target/file).read_bytes()).hexdigest())
            with self.assertRaises(ValueError):creator.create('case','payments/example','core','core.paymentsboundary')
            with self.assertRaises(ValueError):creator.create('case','../../escape','core','core.paymentsboundary')

    def test_pdf_template_places_code_checks_and_case_in_their_owners(self):
        import shutil
        creator=load('new')
        with tempfile.TemporaryDirectory() as temporary:
            creator.ROOT=Path(temporary)
            shutil.copytree(ROOT/'factory/templates/pdf-adapter',creator.ROOT/'factory/templates/pdf-adapter')
            target=creator.create('pdf-adapter','NewBank','io.pdf','io.pdf.newbank')
            self.assertTrue((target/'NewBankAdapter.swift').is_file())
            self.assertTrue((creator.ROOT/'tests/Checks/IO/PDF/Adapters/NewBank/NewBankChecks.swift').is_file())
            manifest=creator.ROOT/'src/reference/cases/pdf/NewBank/case.json'
            self.assertEqual(json.loads(manifest.read_text())['suite'],'io.pdf.newbank')
            self.assertEqual(json.loads(manifest.read_text())['status'],'pending')


if __name__=='__main__':unittest.main()
