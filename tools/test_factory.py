"""Regression checks for conservative factory planning and registry freshness."""
import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace('-', '_'), ROOT / 'tools' / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FactoryTests(unittest.TestCase):
    def test_pdf_is_scoped(self):
        planner=load('affected-checks')
        matrix=planner.plan(['native/Sources/PortfolioIO/PDF/NewBank/Parser.swift'])
        self.assertEqual(matrix, {'include':[{'module':'io','views':False,'package':False}]})

    def test_high_risk_expands(self):
        planner=load('affected-checks')
        for path in ['native/Sources/PortfolioIO/XML/XMLImport.swift',
                     'native/Sources/PortfolioPersistence/Migration.swift']:
            item=planner.plan([path])['include'][0]
            self.assertEqual(item['module'].split(','),planner.ALL)
            self.assertTrue(item['package'])

    def test_all_tracked_paths_owned(self):
        import subprocess
        planner=load('affected-checks')
        for path in subprocess.check_output(['git','ls-files','-z'],cwd=ROOT).decode().split('\0'):
            if path: planner.owner(path,planner.ownership())

    def test_unowned_path_fails(self):
        planner=load('affected-checks')
        with self.assertRaisesRegex(ValueError,'No owner'):
            planner.plan(['unregistered/new.file'])

    def test_empty_diff(self):
        self.assertEqual(load('affected-checks').plan([]),{'include':[]})

    def test_registry_freshness(self):
        load('generate-check-registry').generate(check=True)
        load('generate-view-registry').generate(check=True)


if __name__=='__main__':
    unittest.main()
