"""Regression checks for conservative factory planning and registry freshness."""
import importlib.util
import unittest
from pathlib import Path
from unittest.mock import patch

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
        self.assertEqual(matrix, {'include':[{'module':'io','views':True,'package':False}]})

    def test_high_risk_expands(self):
        planner=load('affected-checks')
        for path in ['native/Sources/PortfolioIO/XML/XMLImport.swift',
                     'native/Sources/PortfolioPersistence/Migration.swift']:
            item=planner.plan([path])['include'][0]
            self.assertEqual(item['module'].split(','),planner.ALL)
            self.assertFalse(item['package'])
            self.assertTrue(item['views'])

    def test_all_tracked_paths_owned(self):
        import subprocess
        planner=load('affected-checks')
        for path in subprocess.check_output(['git','ls-files','-z'],cwd=ROOT).decode().split('\0'):
            if path: planner.owner(path,planner.ownership())

    def test_unowned_path_fails(self):
        planner=load('affected-checks')
        with self.assertRaisesRegex(ValueError,'No owner'):
            planner.plan(['unregistered/new.file'])

    def test_invalid_module_or_risk_cannot_silently_omit_checks(self):
        import json
        import tempfile
        planner = load('affected-checks')
        policy = json.loads((ROOT / 'factory/ownership.json').read_text())
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'factory').mkdir()
            policy['modules'][0]['id'] = 'accidentally-empty'
            for checks, risk in [('unknown', 'normal'), ('core', 'low'), ('', 'normal')]:
                policy['modules'][0]['checks']['PP_CHECK_MODULES'] = checks
                policy['modules'][0]['risk'] = risk
                (root / 'factory/ownership.json').write_text(json.dumps(policy))
                with patch.object(planner, 'ROOT', root), self.assertRaisesRegex(ValueError, 'Invalid check policy'):
                    planner.plan(['README.md'])

    def test_empty_diff(self):
        planner = load('affected-checks')
        self.assertEqual(planner.plan([])['include'][0]['module'].split(','), planner.ALL)

    def test_feature_checks_share_one_build_and_keep_their_modules(self):
        matrix = load('affected-checks').plan([
            'native/Sources/CockpitApp/Features/Payments/State/PaymentState.swift'])
        self.assertEqual(matrix, {'include': [dict(module='core,io,persistence', views=True, package=False)]})

    def test_audited_presentation_keeps_all_views_without_native_rule_execution(self):
        planner = load('affected-checks')
        paths = [
            'native/Sources/CockpitApp/Features/Allocation/Views/AllocationCharts.swift',
            'native/Sources/CockpitApp/DesignSystem/ContextPageTitle.swift',
            'native/Modules/App/AppContracts/Resources/de.lproj/Localizable.strings',
            '.github/factory/scene-map.yml', 'README.md']
        self.assertEqual(planner.plan(paths), {'include': [dict(module='', views=True, package=False)]})
        # Adding State or an unaudited view must promote the entire plan.
        for extra in ['native/Sources/CockpitApp/Features/Payments/State/Draft.swift',
                      'native/Sources/CockpitApp/Features/Payments/Views/PaymentsPage.swift']:
            self.assertEqual(planner.plan(paths + [extra])['include'][0]['module'], 'core,io,persistence')
        for extra in ['native/Sources/CockpitApp/DesignSystem/FinancialVisibility.swift',
                      'native/Modules/App/AppContracts/Document.swift',
                      'native/Sources/CockpitApp/AppShell/AppModel.swift']:
            self.assertEqual(planner.plan(paths + [extra])['include'][0]['module'].split(','), planner.ALL)

    def test_docs_only_is_explicit_and_full_mode_overrides_it(self):
        planner = load('affected-checks')
        docs = ['README.md', 'docs/QUICKSTART.md', 'docs/images/overview.png']
        self.assertEqual(planner.plan(docs), {'include': []})
        self.assertEqual(planner.plan(docs, full=True)['include'][0]['module'].split(','), planner.ALL)
        # Contributor/policy/evidence changes do not take the prose-only exemption.
        for path in ['docs/DEVELOPMENT.md', 'AGENTS.md', 'reference/cases/example/case.json']:
            self.assertEqual(planner.plan([path])['include'][0]['module'].split(','), planner.ALL)

    def test_packaging_is_independent_of_risk_and_mandatory_for_release_inputs(self):
        planner = load('affected-checks')
        for path in ['native/Package.swift', 'native/Resources/Cockpit.icns',
                     'tools/build-native.py', 'tools/native_bundle.py', 'tools/oracle/upstream.json', 'LICENSE']:
            item = planner.plan([path])['include'][0]
            self.assertTrue(item['package'])
            self.assertEqual(item['module'].split(','), planner.ALL)
        item = planner.plan(['README.md'], package=True)['include'][0]
        self.assertTrue(item['package'])
        self.assertEqual(item['module'].split(','), planner.ALL)

    def test_native_changes_cover_app_consumers(self):
        planner = load('affected-checks')
        for path, expected in [('native/Sources/PortfolioCore/Models.swift', planner.ALL),
                               ('native/Sources/PortfolioMarketData/Quotes.swift', ['market', 'authentication'])]:
            item = planner.plan([path])['include'][0]
            self.assertTrue(item['views'])
            self.assertEqual(item['module'].split(','), expected)

    def test_deleted_and_renamed_paths_and_missing_history(self):
        import json
        import shutil
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'tools').mkdir()
            (root / 'factory').mkdir()
            for name in ['affected-checks.py']:
                shutil.copy2(ROOT / 'tools' / name, root / 'tools' / name)
            shutil.copy2(ROOT / 'factory/ownership.json', root / 'factory/ownership.json')
            def git(*args):
                return subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.PIPE).decode().strip()
            git('init', '-q')
            git('config', 'user.email', 'test@example.invalid')
            git('config', 'user.name', 'Test')
            document = root / 'README.md'
            document.write_text('example')
            git('add', '.')
            git('commit', '-qm', 'base')
            base = git('rev-parse', 'HEAD')
            # A rename into an infrastructure path must include the destination.
            git('mv', 'README.md', 'AGENTS.md')
            git('commit', '-qm', 'rename')
            command = ['python3', str(root / 'tools/affected-checks.py'), '--matrix', '--base']
            result = json.loads(subprocess.check_output(command + [base], cwd=root))
            self.assertEqual(result['include'][0]['module'].split(','), load('affected-checks').ALL)
            git('rm', 'AGENTS.md')
            git('commit', '-qm', 'delete')
            result = json.loads(subprocess.check_output(command + ['HEAD^'], cwd=root))
            self.assertTrue(result['include'][0]['views'])
            result = subprocess.run(command + ['missing-base'], cwd=root, capture_output=True)
            self.assertNotEqual(result.returncode, 0)

    def test_final_status_rejects_missing_failed_cancelled_or_unexpected_work(self):
        successful = load('ci-result').successful
        self.assertTrue(successful('success', 'success', 'success', 'true'))
        self.assertTrue(successful('success', 'success', 'skipped', 'false'))
        for result in ['failure', 'cancelled', 'skipped', '']:
            self.assertFalse(successful(result, 'success', 'success', 'true'))
            self.assertFalse(successful('success', result, 'success', 'true'))
        for result in ['failure', 'cancelled', 'skipped', '']:
            self.assertFalse(successful('success', 'success', result, 'true'))
        self.assertFalse(successful('success', 'success', 'failure', 'false'))
        self.assertFalse(successful('success', 'success', 'success', ''))

    def test_cache_identity_tracks_compiler_sdk_image_and_workspace(self):
        import tempfile
        import native_toolchain
        with tempfile.TemporaryDirectory() as temporary:
            sdk = Path(temporary) / 'MacOSX26.5.sdk'
            sdk.mkdir()
            settings = sdk / 'SDKSettings.json'
            settings.write_text('{"Version": "26.5"}')

            def fingerprint(compiler='swift 6', runner='runner A'):
                commands = {('swift', '--version'): compiler, ('sw_vers', '-buildVersion'): runner}
                # xcrun cannot query a standalone SDK under the active Xcode.
                with patch.object(native_toolchain, 'macos_sdk', return_value=sdk), \
                     patch.object(native_toolchain.subprocess, 'check_output',
                                  side_effect=lambda command, **_: commands[tuple(command)]):
                    return native_toolchain.cache_fingerprint()

            original = fingerprint()
            self.assertNotEqual(original, fingerprint(compiler='swift 7'))
            self.assertNotEqual(original, fingerprint(runner='runner B'))
            with patch.object(native_toolchain, 'ROOT', Path('/another-worktree')):
                self.assertNotEqual(original, fingerprint())
            settings.write_text('{"Version": "27.0"}')
            self.assertNotEqual(original, fingerprint())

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
            app=root/'native/Sources/CockpitApp'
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
