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
        matrix=planner.plan(['native/Modules/Importers/PDF/NewBank/Parser.swift'])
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

    def test_new_suite_is_discovered_without_editing_runner(self):
        import tempfile
        generator = load('generate-check-registry')
        with tempfile.TemporaryDirectory() as temporary:
            generator.ROOT = Path(temporary)
            for module in generator.MODULES:
                (generator.ROOT / 'native/Checks' / module).mkdir(parents=True)
            generator.generate()
            path = generator.ROOT / 'native/Checks/IO/NewBankChecks.swift'
            path.write_text('struct NewBankSuite: CheckSuite {\n  static let name = "io.pdf.newbank"\n}\n')
            with self.assertRaisesRegex(SystemExit, 'Stale registries'):
                generator.generate(check=True)
            generator.generate()
            self.assertIn('NewBankSuite.self', path.with_name('IOSuites.swift').read_text())
            generator.generate(check=True)

    def test_pdf_registry_is_fresh(self):
        load('generate-pdf-registry').generate(check=True)

    def test_pdf_registry_discovers_new_provider_and_rejects_duplicate_priority(self):
        import tempfile
        generator=load('generate-pdf-registry')
        with tempfile.TemporaryDirectory() as temporary:
            generator.ROOT=Path(temporary)
            directory=generator.ROOT/'native/Modules/Importers/PDF'
            directory.mkdir(parents=True)
            (directory/'One.swift').write_text('public struct One: PDFAdapter {\n  public static let id = "one"\n  public static let priority = 10\n}\n')
            generator.generate()
            (directory/'Two.swift').write_text('public struct Two: PDFAdapter {\n  public static let id = "two"\n  public static let priority = 20\n}\n')
            with self.assertRaisesRegex(SystemExit,'Stale PDF registry'):generator.generate(check=True)
            generator.generate()
            self.assertIn('Two.self',(directory/'PDFAdapterRegistry.swift').read_text())
            (directory/'Two.swift').write_text((directory/'Two.swift').read_text().replace('priority = 20','priority = 10'))
            with self.assertRaisesRegex(SystemExit,'Duplicate PDF'):generator.generate()

    def test_application_boundaries(self):
        self.assertTrue({'Currencies','Planning','Dashboards'}.issubset(load('check-app-boundaries').validate()))

    def test_feature_template_creates_independent_smoke(self):
        import tempfile
        import shutil
        generator=load('new')
        with tempfile.TemporaryDirectory() as temporary:
            generator.ROOT=Path(temporary)
            shutil.copytree(ROOT/'factory/templates',generator.ROOT/'factory/templates')
            target=generator.create('feature','ExampleFeature','app.example','view.example')
            self.assertTrue((target/'State/ExampleFeatureState.swift').is_file())
            self.assertTrue((target/'Views/ExampleFeatureView.swift').is_file())
            self.assertFalse((target/'Smoke.swift.template').exists())
            smoke=generator.ROOT/'native/UITests/ExampleFeature/ExampleFeatureSmoke.swift'
            self.assertIn('import FeatureExampleFeature',smoke.read_text())
            self.assertIn('"view.example"',smoke.read_text())
            self.assertNotIn('{{',smoke.read_text())
            with self.assertRaisesRegex(ValueError,'already exists'):
                generator.create('feature','ExampleFeature','app.example','view.example')
            with self.assertRaisesRegex(ValueError,'PascalCase'):
                generator.create('feature','invalid-name','app.example','view.example')

    def test_feature_boundary_rejects_peer_and_ui_state(self):
        import tempfile
        validator=load('check-app-boundaries')
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            app=root/'native/Sources/VermoegenApp'
            feature=app/'Features/Example'
            for name in ['State','Views']:(feature/name).mkdir(parents=True)
            (feature/'AGENTS.md').write_text('Feature guide')
            state=feature/'State/Example.swift'
            state.write_text('import Foundation\n')
            (feature/'Views/Example.swift').write_text('import SwiftUI\n')
            (app/'AppShell').mkdir()
            (app/'AppShell/AppModel.swift').write_text('class AppModel {}')
            self.assertEqual(validator.validate(root),['Example'])
            state.write_text('import FeatureOther\n')
            with self.assertRaisesRegex(ValueError,'peer or shell'):validator.validate(root)
            state.write_text('import AppKit\n')
            with self.assertRaisesRegex(ValueError,'imports UI'):validator.validate(root)
            state.write_text('import Foundation\n')
            shared=app/'DesignSystem';shared.mkdir()
            (shared/'Invalid.swift').write_text('import FeatureExample\n')
            with self.assertRaisesRegex(ValueError,'Shared layer'):validator.validate(root)


if __name__=='__main__':
    unittest.main()
