"""Regression checks for native CI, caches and registry freshness."""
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


class NativeToolingTests(unittest.TestCase):
    def test_plan_scopes_platforms_and_packages_mac_release_inputs(self):
        planner = load('affected-checks')
        cases = [
            ([], (True, True, False)),
            (['src/macOS/CockpitApp/Features/Payments/State/PaymentState.swift'], (True, False, False)),
            (['tests/iOS/CockpitPhoneUITests/CockpitPhoneUITests.swift'], (False, True, False)),
            (['src/macOS/Resources/Cockpit.icns'], (True, False, True)),
            (['src/Shared/App/AppCharts/Chart.swift'], (True, True, False)),
            (['Package.swift'], (True, True, True)),
            (['unknown/new.file'], (True, True, False)),
            (['README.md', 'docs/QUICKSTART.md', 'docs/images/overview.png'], (False, False, False)),
        ]
        for paths, (mac, phone, package) in cases:
            with self.subTest(paths=paths):
                result = planner.plan(paths)
                self.assertEqual((result['macos'], result['iphone'], result['package']), (mac, phone, package))
                self.assertEqual(bool(result['iphone_tests']), phone)
        self.assertEqual(planner.plan([], full=True, platform='iphone'),
                         dict(macos=False, iphone=True, macos_native=False, package=False, iphone_tests=None, iphone_unmapped=[]))
        self.assertEqual(planner.plan([], full=True, platform='macos')['iphone_tests'], [])
        self.assertEqual(planner.plan([], full=True, package=True),
                         dict(macos=True, iphone=True, macos_native=True, package=True, iphone_tests=None, iphone_unmapped=[]))
        # A PR changing packaging inputs is still focused; a release explicitly asks for all.
        self.assertTrue(planner.plan(['Package.swift'])['iphone_tests'])

    def test_domain_executable_is_skipped_only_for_known_app_paths(self):
        planner = load('affected-checks')
        for path in ['src/macOS/CockpitApp/Features/Payments/Views/PaymentsPage.swift',
                     'src/Shared/App/AppPresentation/FinancialVisibility.swift',
                     'tests/macOS/ViewChecks/Bookings/CheckBookingEditor.swift']:
            with self.subTest(path=path):
                plan = planner.plan([path])
                self.assertTrue(plan['macos'])
                self.assertFalse(plan['macos_native'])
                for shared in ['src/Shared/Portfolio/PortfolioCore/Valuation/DecimalMath.swift',
                               'src/Shared/Importers/PDF/NewBank/Adapter.swift', 'Package.swift',
                               'tests/Checks/Core/Check.swift', 'src/reference/synthetic.xml',
                               'tools/native_checks.py', 'unknown/file']:
                    self.assertTrue(planner.plan([path, shared])['macos_native'])
                self.assertTrue(planner.plan([path], full=True)['macos_native'])
        self.assertTrue(planner.plan([])['macos_native'])
        self.assertFalse(planner.plan(['README.md'])['macos_native'])

    def test_phone_plan_unions_affected_workflows_and_reports_unmapped_paths(self):
        planner = load('affected-checks')
        holdings = 'src/iOS/CockpitPhoneUI/Features/Securities/PhoneHoldings.swift'
        pdf = 'src/Shared/Portfolio/PortfolioIO/PDF/PDFImport.swift'
        unmapped = 'src/Shared/NewModule/Unmapped.swift'
        focused = planner.plan([holdings])
        self.assertIn('testHoldingsSearchAndReportSettings', focused['iphone_tests'])
        self.assertNotIn('testBackupRoundTripThroughFiles', focused['iphone_tests'])
        self.assertEqual(focused['iphone_unmapped'], [])
        self.assertEqual(planner.plan([pdf])['iphone_tests'],
                         ['testAccountPDFImportRoutesBothLegsToTheChosenAccounts'])
        combined = planner.plan([pdf, holdings, unmapped, pdf])
        self.assertEqual(combined['iphone_tests'], sorted(set(
            focused['iphone_tests'] + planner.plan([pdf])['iphone_tests'] + list(planner.PHONE_SMOKE))))
        self.assertEqual(combined['iphone_unmapped'], [unmapped])

    def test_phone_workflow_mapping_covers_all_current_test_methods(self):
        planner = load('affected-checks')
        source = (ROOT / planner.PHONE_SUITE).read_text()
        import re
        declared = set(re.findall(r'^  func (test\w+)\(\)', source, flags=re.MULTILINE))
        self.assertTrue(declared)
        self.assertEqual(set(planner.phone_methods(source)), declared)
        self.assertEqual({test for _, names in planner.PHONE_RULES for test in names}, declared)

    def test_deleted_and_renamed_paths_and_missing_history(self):
        import json
        import shutil
        import subprocess
        import sys
        import tempfile
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'tools').mkdir()
            shutil.copy2(ROOT / 'tools/affected-checks.py', root / 'tools/affected-checks.py')

            def git(*args):
                return subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.PIPE).decode().strip()

            git('init', '-q')
            git('config', 'user.email', 'test@example.invalid')
            git('config', 'user.name', 'Test')
            mac = root / 'src/macOS/Move.swift'
            phone = root / 'src/iOS/Move.swift'
            for source in (mac, phone):
                source.parent.mkdir(parents=True)
            mac.write_text('example')
            git('add', '.')
            git('commit', '-qm', 'base')
            base = git('rev-parse', 'HEAD')
            git('mv', str(mac), str(phone))
            git('commit', '-qm', 'rename')
            command = [sys.executable, 'tools/affected-checks.py', '--base']
            result = json.loads(subprocess.check_output(command + [base], cwd=root))
            self.assertTrue(result['macos'])
            self.assertTrue(result['iphone'])
            self.assertFalse(result['package'])
            self.assertEqual(result['iphone_unmapped'], ['src/iOS/Move.swift'])
            git('rm', str(phone))
            git('commit', '-qm', 'delete')
            result = json.loads(subprocess.check_output(command + ['HEAD^'], cwd=root))
            self.assertFalse(result['macos'])
            self.assertTrue(result['iphone'])
            self.assertFalse(result['package'])
            result = subprocess.run(command + ['missing-base'], cwd=root, capture_output=True)
            self.assertNotEqual(result.returncode, 0)

    def test_phone_suite_diff_runs_edited_methods_and_smoke_for_helper_changes(self):
        import json
        import shutil
        import subprocess
        import sys
        import tempfile
        planner = load('affected-checks')
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'tools').mkdir()
            shutil.copy2(ROOT / 'tools/affected-checks.py', root / 'tools/affected-checks.py')
            suite = root / planner.PHONE_SUITE
            suite.parent.mkdir(parents=True)
            original = 'class Suite {\n  func testChanged() {\n    old()\n  }\n' \
                       '  func testUnchanged() {\n    stable()\n  }\n  private func helper() {}\n}\n'
            suite.write_text(original)

            def git(*args):
                subprocess.run(['git', *args], cwd=root, check=True, capture_output=True)

            git('init', '-q')
            git('add', '.')
            git('-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'base')
            command = [sys.executable, 'tools/affected-checks.py']
            suite.write_text(original.replace('old()', 'new()'))
            result = json.loads(subprocess.check_output(command, cwd=root))
            self.assertEqual(result['iphone_tests'], ['testChanged'])
            git('add', planner.PHONE_SUITE)
            git('-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'edit')
            suite.write_text(suite.read_text().replace('helper()', 'updatedHelper()'))
            result = json.loads(subprocess.check_output(command + ['--base', 'HEAD^'], cwd=root))
            self.assertEqual(result['iphone_tests'], ['testChanged'])
            result = json.loads(subprocess.check_output(command, cwd=root))
            self.assertEqual(result['iphone_tests'], sorted(planner.PHONE_SMOKE))

    def test_phone_discovery_and_sharding_preserve_every_test_once(self):
        phone = load('test-phone')
        names = ['testBackupRoundTripThroughFiles', 'testLinkedPortfolioSavesBackToSelectedFile',
                 'testAccountExample', 'testExample', 'testOtherExample']
        lines = [phone.SUITE + name + '()' for name in names]
        tests = phone.parse_tests('Plan CockpitPhone\n\t' + '\n\t'.join(lines))
        groups = phone.shards(tests, 2)
        self.assertEqual(len(groups), 2)
        self.assertEqual(sorted(test for group in groups for test in group), sorted(tests))
        self.assertEqual(groups, phone.shards(list(reversed(tests)), 2))
        self.assertNotIn(tests[1], next(group for group in groups if tests[0] in group))
        with self.assertRaises(ValueError):
            phone.parse_tests('\n'.join([lines[0], lines[0]]))
        with self.assertRaises(ValueError):
            phone.parse_tests('Plan CockpitPhone\n')
        with self.assertRaises(ValueError):
            phone.parse_tests(lines[0] + '\nUnexpectedOtherSuite/Test/testExample()')

    def test_phone_selection_requires_explicit_full_or_nonempty_methods(self):
        import argparse
        phone = load('test-phone')
        self.assertEqual(phone.parse_selection('null'), [])
        self.assertEqual(phone.parse_selection('["testExample"]'), ['testExample'])
        for value in ('', '[]', '{}', '"null"', '["testExample", "testExample"]', '[{}]', '["--workers"]'):
            with self.subTest(value=value), self.assertRaises(argparse.ArgumentTypeError):
                phone.parse_selection(value)

    def test_final_status_rejects_missing_failed_cancelled_or_unexpected_work(self):
        successful = load('ci-result').successful
        for mac, phone in [('true', 'true'), ('true', 'false'), ('false', 'true'), ('false', 'false')]:
            passing = ['success', 'success', 'success' if mac == 'true' else 'skipped',
                       'success' if phone == 'true' else 'skipped', mac, phone]
            self.assertTrue(successful(*passing))
            for index in range(4):
                for result in ['success', 'failure', 'cancelled', 'skipped', '']:
                    if result == passing[index]:
                        continue
                    with self.subTest(mac=mac, phone=phone, index=index, result=result):
                        failed = passing.copy()
                        failed[index] = result
                        self.assertFalse(successful(*failed))
        self.assertFalse(successful('success', 'success', 'success', 'success', '', 'true'))
        self.assertFalse(successful('success', 'success', 'success', 'success', 'true', ''))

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

    def test_phone_cache_separates_sdks_and_xcode_builds(self):
        import tempfile
        import native_toolchain
        with tempfile.TemporaryDirectory() as temporary:
            sdk_path = Path(temporary)
            settings = sdk_path / 'SDKSettings.plist'
            settings.write_text('iOS SDK A')
            with patch.object(native_toolchain, 'sdk_path', return_value=sdk_path):
                def fingerprint(sdk, xcode):
                    with patch.object(native_toolchain.subprocess, 'check_output',
                                      side_effect=['Swift 6', 'runner A', xcode]):
                        return native_toolchain.cache_fingerprint(sdk)
                simulator = fingerprint('iphonesimulator', 'Xcode A')
                self.assertNotEqual(simulator, fingerprint('iphoneos', 'Xcode A'))
                self.assertNotEqual(simulator, fingerprint('iphonesimulator', 'Xcode B'))
                settings.write_text('iOS SDK B')
                self.assertNotEqual(simulator, fingerprint('iphonesimulator', 'Xcode A'))

    def test_registry_freshness(self):
        load('generate-check-registry').generate(check=True)
        load('generate-view-registry').generate(check=True)

    def test_new_suite_is_discovered_without_editing_runner(self):
        import tempfile
        generator = load('generate-check-registry')
        with tempfile.TemporaryDirectory() as temporary:
            generator.ROOT = Path(temporary)
            for module in generator.MODULES:
                (generator.ROOT / 'tests/Checks' / module).mkdir(parents=True)
            generator.generate()
            path = generator.ROOT / 'tests/Checks/IO/NewBankChecks.swift'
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
            directory=generator.ROOT/'src/Shared/Importers/PDF'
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

    def test_target_boundaries_reject_reverse_and_cross_platform_edges(self):
        validator = load('check-app-boundaries')

        def target(name, path, *dependencies):
            return dict(name=name, path=path, dependencies=[{'byName': [dep, None]} for dep in dependencies])

        shared = target('AppSession', 'src/Shared/App/AppSession')
        mac = target('Mac', 'src/macOS/App', 'AppSession')
        phone = target('PhoneUI', 'src/iOS/PhoneUI', 'AppSession')
        preview = target('Preview', 'src/iOS/PreviewHost', 'PhoneUI')
        validator.validate_target_boundaries([shared, mac, phone, preview])
        for consumer, dependency in [(shared, mac), (shared, phone), (mac, phone), (phone, mac)]:
            with self.subTest(consumer=consumer['name'], dependency=dependency['name']):
                invalid = dict(consumer, dependencies=[{'target': [dependency['name'], None]}])
                targets = [invalid if item is consumer else item for item in [shared, mac, phone, preview]]
                with self.assertRaisesRegex(ValueError, 'Invalid platform dependency'):
                    validator.validate_target_boundaries(targets)

    def test_feature_boundary_rejects_peer_and_ui_state(self):
        import tempfile
        validator=load('check-app-boundaries')
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            app=root/'src/macOS/CockpitApp'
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

    def test_domain_check_selection_rejects_indirect_app_dependencies(self):
        validator = load('check-app-boundaries')
        targets = [
            dict(name='PortfolioChecks', path='tests/Checks', dependencies=[{'byName': ['Support', None]}]),
            dict(name='Support', path='tests/Support', dependencies=[{'target': ['Presentation', None]}]),
            dict(name='Presentation', path='src/Shared/App/AppPresentation', dependencies=[]),
        ]
        with self.assertRaisesRegex(ValueError, 'Domain checks depend on app code'):
            validator.validate_target_boundaries(targets)
        targets[1]['dependencies'] = []
        validator.validate_target_boundaries(targets)


if __name__=='__main__':
    unittest.main()
