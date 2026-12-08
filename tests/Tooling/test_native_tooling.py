"""Regression checks for native CI, caches and registry freshness."""
import shutil
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.cockpit_tools import ROOT, toolchain as native_toolchain
from tools.cockpit_tools.generation import check_registry, pdf_registry, view_registry
from tools.cockpit_tools.iphone import test as phone
from tools.cockpit_tools.iphone import toolchain as phone_toolchain
from tools.cockpit_tools.verification import affected as planner, app_boundaries as validator, ci_result


def copy_planner(root):
    """Run the public entry point against an isolated Git history."""
    files = (
        '.gitignore', 'tools/__init__.py', 'tools/_entry.py', 'tools/affected-checks.py',
        'tools/cockpit_tools/__init__.py', 'tools/cockpit_tools/verification/__init__.py',
        'tools/cockpit_tools/verification/affected.py', 'tools/cockpit_tools/verification/phone_impact.py',
    )
    for relative in files:
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / relative, path)


class NativeToolingTests(unittest.TestCase):
    def test_candidate_suites_follow_build_inputs(self):
        cases = [
            ([], []),
            (['docs/contributing/screenshots.md', 'src/iOS/AGENTS.md', 'src/website/index.html'], []),
            (['tests/iOS/Example.swift', 'docs/images/phone.png'], ['iphone']),
            (['src/macOS/Resources/Cockpit.icns', 'src/iOS/README.md'], ['macos']),
            (['src/Shared/App/Chart.swift'], ['macos', 'iphone']),
            (['Package.swift'], ['macos', 'iphone']),
            (['src/reference/cases/pdf/fintechgroupbank-cash/synthetic-cash.txt'], ['macos', 'iphone']),
            (['src/reference/cases/pdf/akfbank/NOTICE.md'], ['macos']),
            (['.github/workflows/cockpit-review.yml', 'tests/Tooling/test_factory.py'], ['tooling']),
            (['tools/build-mac.py'], ['macos', 'tooling']),
            (['tools/test-phone.py'], ['iphone', 'tooling']),
            (['src/iOS/Screen.swift', 'tools/cockpit_tools/verification/affected.py'], ['iphone', 'tooling']),
        ]
        for paths, expected in cases:
            with self.subTest(paths=paths):
                self.assertEqual(planner.candidate_suites(paths), expected)

    def test_plan_scopes_platforms_and_packages_mac_release_inputs(self):
        cases = [
            ([], (True, True, False)),
            (['src/macOS/CockpitApp/Features/Payments/State/PaymentState.swift'], (True, False, False)),
            (['tests/iOS/CockpitPhoneUITests/CockpitPhoneUITests.swift'], (False, True, False)),
            (['src/macOS/Resources/Cockpit.icns'], (True, False, True)),
            (['.github/workflows/macOS.yml'], (True, True, True)),
            (['.github/workflows/cockpit-issues.yml'], (True, True, False)),
            (['.github/workflows/cockpit-review.yml'], (True, True, False)),
            (['.github/workflows/cockpit-iphone.yml'], (True, True, False)),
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
        for path in ['src/macOS/CockpitApp/Features/Payments/Views/PaymentsPage.swift',
                     'src/Shared/App/AppPresentation/FinancialVisibility.swift',
                     'tests/macOS/ViewChecks/Bookings/CheckBookingEditor.swift']:
            with self.subTest(path=path):
                plan = planner.plan([path])
                self.assertTrue(plan['macos'])
                self.assertFalse(plan['macos_native'])
                for shared in ['src/Shared/Portfolio/PortfolioCore/Valuation/DecimalMath.swift',
                               'src/Shared/Importers/PDF/NewBank/Adapter.swift', 'Package.swift',
                               'tests/Checks/Core/Check.swift', 'src/reference/fixtures/synthetic.xml',
                               'tools/native_checks.py', 'unknown/file']:
                    self.assertTrue(planner.plan([path, shared])['macos_native'])
                self.assertTrue(planner.plan([path], full=True)['macos_native'])
        self.assertTrue(planner.plan([])['macos_native'])
        self.assertFalse(planner.plan(['README.md'])['macos_native'])

    def test_relocated_tooling_preserves_platform_package_and_smoke_selection(self):
        pairs = (
            ('tools/build-phone.py', 'iphone/build.py'),
            ('tools/test-phone.py', 'iphone/test.py'),
            ('tools/phone_toolchain.py', 'iphone/toolchain.py'),
            ('tools/capture-phone.py', 'iphone/capture.py'),
            ('tools/build-mac.py', 'macos/build.py'),
            ('tools/native_bundle.py', 'macos/bundle.py'),
            ('tools/native_icon.py', 'macos/icon.py'),
            ('tools/icon.swift', 'macos/icon.swift'),
            ('tools/capture-screenshots.py', 'macos/capture.py'),
            ('tools/build-dmg.py', 'release/dmg.py'),
            ('tools/native_release.py', 'release/evidence.py'),
            ('tools/affected-checks.py', 'verification/affected.py'),
            ('tools/check-native.py', 'verification/native.py'),
            ('tools/verify-mac.py', 'verification/macos.py'),
            ('tools/native_checks.py', 'verification/mac_checks.py'),
        )
        for previous, moved in pairs:
            current = f'tools/cockpit_tools/{moved}'
            with self.subTest(path=current):
                old_plan, new_plan = planner.plan([previous]), planner.plan([current])
                for key in ('macos', 'macos_native', 'iphone', 'package', 'iphone_tests'):
                    self.assertEqual(old_plan[key], new_plan[key])
                self.assertEqual(bool(old_plan['iphone_unmapped']), bool(new_plan['iphone_unmapped']))

    def test_phone_plan_unions_affected_workflows_and_reports_unmapped_paths(self):
        example = planner.plan(['src/reference/fixtures/synthetic.xml'])
        self.assertEqual(example['iphone_unmapped'], [])
        self.assertEqual(example['iphone_tests'], sorted(set(
            planner.PHONE_SMOKE + planner.PHONE_XML + planner.PHONE_HOLDINGS)))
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

    def test_phone_settings_changes_select_display_language_and_currency_workflows(self):
        tests = planner.plan(['src/iOS/CockpitPhoneUI/Features/Settings/PhoneSettings.swift'])['iphone_tests']
        self.assertTrue({
            'testBaseCurrencySavesAndPersistsAfterRelaunch', 'testLanguageSettingAppliesImmediatelyAndPersists',
            'testInactiveSecurityVisibilityFollowsSettings', 'testSettingsHideValuesPersistsAndCanBeReversedFromOverview',
        }.issubset(tests))

    def test_phone_suite_discovery_includes_methods_without_a_workflow_rule(self):
        source = (ROOT / planner.PHONE_SUITE).read_text()
        import re
        declared = set(re.findall(r'^  func (test\w+)\(\)', source, flags=re.MULTILINE))
        self.assertTrue(declared)
        snapshot = planner.phone_impact.TestSources({planner.PHONE_SUITE: source})
        self.assertTrue(snapshot.supported)
        self.assertEqual(snapshot.tests, declared)

    def test_helper_reached_from_setup_requires_full_discovery(self):
        source = """final class ExampleTests: XCTestCase {
  override func setUp() {
    prepare()
  }
  private func prepare() {
    resetState()
  }
  private func resetState() {
    reset(1)
  }
  func testExample() {
    check()
  }
}
"""
        snapshot = planner.phone_impact.TestSources
        self.assertIsNone(snapshot({'Suite.swift': source.replace('reset(1)', 'reset(2)')})
                          .changed_tests(snapshot({'Suite.swift': source})))

    def test_phone_export_presentation_selects_file_workflows(self):
        selected = planner.plan(['src/iOS/CockpitPhoneUI/AppShell/PhoneRootView.swift'])
        self.assertFalse(selected['macos'])
        self.assertTrue(selected['iphone'])
        for method in ('testLinkedPortfolioSavesBackToSelectedFile', 'testBackupRoundTripThroughFiles',
                       'testPPXMLRoundTripThroughFilesAndCancelReplacement',
                       'testPortfolioExportCanBeCancelledAndRetried'):
            self.assertIn(method, selected['iphone_tests'])

    def test_deleted_and_renamed_paths_and_missing_history(self):
        import json
        import subprocess
        import sys
        import tempfile
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            copy_planner(root)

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
            candidate = [sys.executable, str(ROOT / 'tools/affected-checks.py'), '--candidate', '--base']
            self.assertEqual(json.loads(subprocess.check_output(candidate + [base], cwd=root)), ['macos', 'iphone'])
            git('rm', str(phone))
            git('commit', '-qm', 'delete')
            result = json.loads(subprocess.check_output(command + ['HEAD^'], cwd=root))
            self.assertFalse(result['macos'])
            self.assertTrue(result['iphone'])
            self.assertFalse(result['package'])
            self.assertEqual(json.loads(subprocess.check_output(candidate + ['HEAD^'], cwd=root)), ['iphone'])
            self.assertEqual(json.loads(subprocess.check_output(candidate + ['HEAD'], cwd=root)), [])
            result = subprocess.run(command + ['missing-base'], cwd=root, capture_output=True)
            self.assertNotEqual(result.returncode, 0)

    def test_adding_a_test_with_a_blank_separator_selects_only_the_new_method(self):
        before = 'class Suite {\n  func testFirst() {\n    first()\n  }\n}\n'
        after = before[:-2] + '\n  func testAdded() {\n    added()\n  }\n}\n'
        self.assertEqual(planner.changed_phone_methods(before, after), {'testAdded'})

    def test_phone_suite_diff_runs_edited_methods_and_smoke_for_helper_changes(self):
        import json
        import subprocess
        import sys
        import tempfile
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            copy_planner(root)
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
        names = ['testBackupRoundTripThroughFiles', 'testLinkedPortfolioSavesBackToSelectedFile',
                 'testAccountExample', 'testExample', 'testOtherExample']
        lines = [phone.SUITE + name + '()' for name in names]
        tests = phone.parse_tests('Plan CockpitPhone\n\t' + '\n\t'.join(lines))
        extra = 'CockpitPhoneUITests/AnotherFeatureTests/testExample'
        self.assertEqual(phone.parse_tests(extra + '()'), [extra])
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

    def test_phone_pool_reuses_only_its_available_device_for_this_runtime(self):
        import json
        import tempfile
        from uuid import uuid4

        original, replacement = (str(uuid4()).upper() for _ in range(2))
        with tempfile.TemporaryDirectory() as temporary, \
                patch.object(phone_toolchain, 'make_simulator', side_effect=[original, replacement]) as create, \
                patch.object(phone_toolchain.subprocess, 'check_output') as listing:
            args = (Path(temporary), 1, 'phone-type', 'runtime')
            self.assertEqual(phone_toolchain.pooled_simulator(*args), original)
            device = {'udid': original, 'deviceTypeIdentifier': 'phone-type', 'isAvailable': True}
            listing.return_value = json.dumps({'devices': {'runtime': [device]}})
            self.assertEqual(phone_toolchain.pooled_simulator(*args), original)
            create.assert_called_once()
            listing.return_value = json.dumps({'devices': {'other-runtime': [device]}})
            self.assertEqual(phone_toolchain.pooled_simulator(*args), replacement)
            self.assertEqual(create.call_count, 2)

    def test_phone_explicit_ids_skip_discovery_and_short_names_keep_all_matches(self):
        import tempfile
        primary = phone.SUITE + 'testExample'
        other = 'CockpitPhoneUITests/OtherTests/testExample'
        all_tests = [primary, other, phone.SUITE + 'testOther']
        with tempfile.TemporaryDirectory() as temporary, patch.object(phone, 'enumerate_tests', return_value=all_tests) as discover:
            directory = Path(temporary)
            self.assertEqual(phone.select_tests([primary], None, None, directory), [primary])
            self.assertEqual((directory / 'tests.txt').read_text().splitlines(), [primary])
            discover.assert_not_called()
            self.assertEqual(phone.select_tests([], None, None, directory), all_tests)
            self.assertEqual(phone.select_tests([primary, 'testExample'], None, None, directory), [primary, other])
            with self.assertRaisesRegex(SystemExit, 'testMissing'):
                phone.select_tests(['testMissing'], None, None, directory)

    def test_phone_results_preserve_exact_test_ids_status_and_multiplicity(self):
        prefix = 'test://com.apple.xcode/CockpitPhone/'
        first = phone.SUITE + 'testExample'
        second = 'CockpitPhoneUITests/OtherTests/testExample'
        cases = [{'nodeType': 'Test Case', 'nodeIdentifierURL': prefix + test, 'result': status}
                 for test, status in [(first, 'Passed'), (second, 'Skipped'), (first, 'Passed')]]
        nodes = [{'nodeType': 'Test Plan', 'children': [{'nodeType': 'Test Suite', 'children': cases}]}]
        self.assertEqual(list(phone.recorded_cases(nodes)), [(first, 'Passed'), (second, 'Skipped'), (first, 'Passed')])

    def test_phone_selection_requires_explicit_full_or_nonempty_methods(self):
        import argparse
        self.assertEqual(phone.parse_selection('null'), [])
        self.assertEqual(phone.parse_selection('["testExample"]'), ['testExample'])
        for value in ('', '[]', '{}', '"null"', '["testExample", "testExample"]', '[{}]', '["--workers"]'):
            with self.subTest(value=value), self.assertRaises(argparse.ArgumentTypeError):
                phone.parse_selection(value)

    def test_final_status_rejects_missing_failed_cancelled_or_unexpected_work(self):
        successful = ci_result.successful
        for mac in ['true', 'false']:
            passing = ['success', 'success', 'success' if mac == 'true' else 'skipped', mac]
            self.assertTrue(successful(*passing))
            for index in range(3):
                for result in ['success', 'failure', 'cancelled', 'skipped', '']:
                    if result == passing[index]:
                        continue
                    with self.subTest(mac=mac, index=index, result=result):
                        failed = passing.copy()
                        failed[index] = result
                        self.assertFalse(successful(*failed))
        self.assertFalse(successful('success', 'success', 'success', ''))
        self.assertFalse(successful('success', 'success', 'skipped', ''))

    def test_cache_identity_tracks_compiler_sdk_image_and_workspace(self):
        import tempfile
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
        check_registry.generate(check=True)
        view_registry.generate(check=True)

    def test_new_suite_is_discovered_without_editing_runner(self):
        import tempfile
        generator = check_registry
        with tempfile.TemporaryDirectory() as temporary, patch.object(generator, 'ROOT', Path(temporary)):
            for module in generator.MODULES:
                (generator.ROOT / 'tests/Checks' / module).mkdir(parents=True)
            generator.generate()
            path = generator.ROOT / 'tests/Checks/IO/NewBankChecks.swift'
            path.write_text('struct NewBankSuite: CheckSuite {\n  static let name = "io.pdf.newbank"\n}\n')
            adapter = path.parent / 'PDF/Adapters/NewBank/FixtureChecks.swift'
            adapter.parent.mkdir(parents=True)
            adapter.write_text('struct FixtureSuite: CheckSuite {\n  static let name = "io.pdf.fixture"\n}\n')
            with self.assertRaisesRegex(SystemExit, 'Stale registries'):
                generator.generate(check=True)
            generator.generate()
            registry = path.with_name('IOSuites.swift').read_text()
            serial, adapters = registry.split('static let pdfAdapters:')
            self.assertIn('NewBankSuite.self', serial)
            self.assertNotIn('FixtureSuite.self', serial)
            self.assertIn('FixtureSuite.self', adapters)
            self.assertNotIn('NewBankSuite.self', adapters)
            generator.generate(check=True)

    def test_pdf_registry_is_fresh(self):
        pdf_registry.generate(check=True)

    def test_pdf_registry_discovers_new_provider_and_rejects_duplicate_priority(self):
        import tempfile
        generator=pdf_registry
        with tempfile.TemporaryDirectory() as temporary, patch.object(generator, 'ROOT', Path(temporary)):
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
        self.assertTrue({'Currencies','Planning','Dashboards'}.issubset(validator.validate()))

    def test_target_boundaries_reject_reverse_and_cross_platform_edges(self):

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
