"""Regression checks for native CI, caches and registry freshness."""
import shutil
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.cockpit_tools import ROOT, toolchain as native_toolchain
from tools.cockpit_tools.generation import check_registry, pdf_registry, view_registry
from tools.cockpit_tools.iphone import test as phone
from tools.cockpit_tools.verification import affected as planner, app_boundaries as validator, ci_result


def copy_planner(root):
    """Run the public entry point against an isolated Git history."""
    files = (
        '.gitignore', 'tools/__init__.py', 'tools/_entry.py', 'tools/affected-checks.py',
        'tools/cockpit_tools/__init__.py', 'tools/cockpit_tools/verification/__init__.py',
        'tools/cockpit_tools/verification/affected.py',
    )
    for relative in files:
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / relative, path)


class NativeToolingTests(unittest.TestCase):
    def test_plan_scopes_platforms_and_packages_mac_release_inputs(self):
        cases = [
            ([], (True, True, False)),
            (['src/macOS/CockpitApp/Features/Payments/State/PaymentState.swift'], (True, False, False)),
            (['tests/iOS/CockpitPhoneUITests/CockpitPhoneUITests.swift'], (False, True, False)),
            (['src/macOS/Resources/Cockpit.icns'], (True, False, True)),
            (['.github/workflows/macOS.yml'], (True, False, True)),
            (['.github/workflows/iOS-iPhone.yml'], (False, True, False)),
            (['src/Shared/App/AppCharts/Chart.swift'], (True, True, False)),
            (['Package.swift'], (True, True, True)),
            (['unknown/new.file'], (True, True, False)),
            (['README.md', 'docs/QUICKSTART.md', 'docs/images/overview.png'], (False, False, False)),
        ]
        for paths, (mac, phone, package) in cases:
            with self.subTest(paths=paths):
                result = planner.plan(paths)
                self.assertEqual((result['macos'], result['iphone'], result['package']), (mac, phone, package))
                self.assertEqual(result['iphone_tests'] != [], phone)
        explicit = planner.plan([], full=True, platform='iphone')
        self.assertFalse(explicit['macos'] or explicit['macos_native'] or explicit['package'])
        self.assertIsNone(explicit['iphone_tests'])
        self.assertEqual(explicit['iphone_full_reasons'], [{'path': None, 'reason': 'Full verification was requested.'}])
        mac_only = planner.plan([], full=True, platform='macos')
        self.assertEqual(mac_only['iphone_tests'], [])
        self.assertEqual(mac_only['iphone_full_reasons'], [])
        release = planner.plan([], full=True, package=True)
        self.assertTrue(all(release[key] for key in ('macos', 'iphone', 'macos_native', 'package')))
        self.assertIsNone(release['iphone_tests'])
        self.assertEqual(release['iphone_full_reasons'], [
            {'path': None, 'reason': 'Release packaging requests full iPhone coverage.'}])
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
        fixture = 'src/reference/fixtures/synthetic.xml'
        example = planner.plan([fixture])
        self.assertEqual(example['iphone_unmapped'], [])
        self.assertEqual(example['iphone_tests'], sorted(set(
            planner.PHONE_SMOKE + planner.PHONE_XML + planner.PHONE_HOLDINGS)))
        holdings = 'src/iOS/CockpitPhoneUI/Features/Securities/PhoneHoldings.swift'
        pdf = 'src/Shared/Portfolio/PortfolioIO/PDF/PDFImport.swift'
        unmapped = 'tools/unknown-file'
        focused = planner.plan([holdings])
        self.assertIn('testHoldingsSearchAndReportSettings', focused['iphone_tests'])
        self.assertNotIn('testBackupRoundTripThroughFiles', focused['iphone_tests'])
        self.assertEqual(focused['iphone_unmapped'], [])
        self.assertEqual(planner.plan([pdf])['iphone_tests'],
                         ['testAccountPDFImportRoutesBothLegsToTheChosenAccounts'])
        combined = planner.plan([pdf, holdings, unmapped, pdf, fixture])
        self.assertEqual(combined['iphone_tests'], sorted(set(
            focused['iphone_tests'] + planner.plan([pdf])['iphone_tests'] + example['iphone_tests'])))
        self.assertEqual(combined['iphone_unmapped'], [unmapped])
        self.assertEqual(combined['iphone_full_reasons'], [])
        reasons = combined['iphone_test_reasons']
        self.assertEqual(sorted(reasons), combined['iphone_tests'])
        self.assertEqual([entry['path'] for entry in reasons['testHoldingsSearchAndReportSettings']],
                         [holdings, fixture])
        self.assertEqual([entry['path'] for entry in reasons['testAccountPDFImportRoutesBothLegsToTheChosenAccounts']],
                         [pdf])
        self.assertEqual([entry['path'] for entry in reasons['testGermanPrivacy']], [fixture, unmapped])
        self.assertTrue(all(entry['reason'] for entries in reasons.values() for entry in entries))

    def test_unmapped_phone_and_shared_sources_force_the_full_suite(self):
        paths = [
            'src/Shared/App/AppCharts/NewChartPrimitive.swift',
            'src/Shared/App/AppContracts/DocumentAccess.swift',
            'src/iOS/CockpitPhoneUI/AppShell/PhoneModel.swift',
            'src/iOS/CockpitPhoneUI/Features/Future/PhoneFuture.swift',
            'src/iOS/CockpitPhoneUI/Preview/PhonePreviewScenes.swift',
        ]
        result = planner.plan([*paths, 'src/iOS/CockpitPhoneUI/Features/Securities/PhoneHoldings.swift'])
        self.assertTrue(result['macos'] and result['iphone'])
        self.assertIsNone(result['iphone_tests'])
        self.assertEqual(result['iphone_unmapped'], paths)
        self.assertEqual(result['iphone_test_reasons'], {})
        self.assertEqual([entry['path'] for entry in result['iphone_full_reasons']], paths)
        self.assertTrue(all('No workflow mapping' in entry['reason'] for entry in result['iphone_full_reasons']))

    def test_prose_does_not_trigger_the_phone_fallback(self):
        guides = ['AGENTS.md', 'docs/contributing/verification.md', 'src/Shared/App/README.md',
                  'src/iOS/CockpitPhoneUI/Features/Securities/AGENTS.md', f'{planner.PHONE_DIRECTORY}/README.md']
        result = planner.plan(guides)
        self.assertFalse(result['macos'] or result['iphone'])
        self.assertEqual(result['iphone_tests'], [])
        self.assertEqual(result['iphone_full_reasons'], [])
        self.assertEqual(result['iphone_unmapped'], [])
        payments = 'src/iOS/CockpitPhoneUI/Features/Payments/PhonePayments.swift'
        self.assertEqual(planner.plan([payments, *guides]), planner.plan([payments]))

    def test_phone_workflow_mapping_covers_all_current_test_methods(self):
        source = planner.suite_source()
        import re
        declared = set(re.findall(r'^  func (test\w+)\(\)', source, flags=re.MULTILINE))
        self.assertTrue(declared)
        self.assertEqual(set(planner.phone_methods(source)), declared)
        self.assertEqual({test for _, names in planner.PHONE_RULES for test in names}, declared)

    def test_shared_market_coordinator_selects_phone_currency_and_quote_scenarios(self):
        path = 'src/Shared/App/FeatureState/MarketData/MarketDataCoordinator.swift'
        result = planner.plan([path])
        self.assertTrue(result['macos'] and result['iphone'])
        self.assertEqual(result['iphone_unmapped'], [])
        self.assertIn('testCurrencyHistoryAndConverterUseDownloadedRates', result['iphone_tests'])
        self.assertIn('testWatchlistQuoteUpdateAndRefreshAfterReopening', result['iphone_tests'])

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
            self.assertIsNone(result['iphone_tests'])
            git('rm', str(phone))
            git('commit', '-qm', 'delete')
            result = json.loads(subprocess.check_output(command + ['HEAD^'], cwd=root))
            self.assertFalse(result['macos'])
            self.assertTrue(result['iphone'])
            self.assertFalse(result['package'])
            result = subprocess.run(command + ['missing-base'], cwd=root, capture_output=True)
            self.assertNotEqual(result.returncode, 0)

    def test_phone_suite_diff_attributes_methods_to_files_and_uses_full_for_helper_edits(self):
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
            reports = suite.with_name('ReportsScenarios.swift')
            reports.write_text('extension Suite {\n  func testReport() {\n    report()\n  }\n}\n')

            def git(*args):
                subprocess.run(['git', *args], cwd=root, check=True, capture_output=True)

            git('init', '-q')
            git('add', '.')
            git('-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'base')
            command = [sys.executable, 'tools/affected-checks.py']
            suite.write_text(original.replace('old()', 'new()'))
            reports.write_text(reports.read_text().replace('report()', 'updatedReport()'))
            result = json.loads(subprocess.check_output(command, cwd=root))
            self.assertEqual(result['iphone_tests'], ['testChanged', 'testReport'])
            self.assertEqual({method: [entry['path'] for entry in reasons]
                              for method, reasons in result['iphone_test_reasons'].items()},
                             {'testChanged': [planner.PHONE_SUITE],
                              'testReport': [f'{planner.PHONE_DIRECTORY}/ReportsScenarios.swift']})
            git('add', '.')
            git('-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'edit')
            suite.write_text(suite.read_text().replace('helper()', 'updatedHelper()'))
            result = json.loads(subprocess.check_output(command + ['--base', 'HEAD^'], cwd=root))
            self.assertEqual(result['iphone_tests'], ['testChanged', 'testReport'])
            result = json.loads(subprocess.check_output(command, cwd=root))
            self.assertIsNone(result['iphone_tests'])
            self.assertEqual(result['iphone_full_reasons'], [{
                'path': planner.PHONE_SUITE,
                'reason': 'Source outside XCTest methods changed; shared setup or helpers may affect every scenario.',
            }])
            self.assertEqual(result['iphone_unmapped'], [])

    def test_explicit_test_path_without_history_and_deleted_methods_require_full_suite(self):
        scenario = f'{planner.PHONE_DIRECTORY}/ReportsScenarios.swift'
        before = 'extension Suite {\n  func testReport() {\n    report()\n  }\n}\n'
        after = 'extension Suite {\n}\n'
        result = planner.plan([scenario])
        self.assertIsNone(result['iphone_tests'])
        self.assertIn('without a scenario-level source comparison', result['iphone_full_reasons'][0]['reason'])
        result = planner.plan([scenario], phone_test_changes={scenario: planner.changed_phone_methods(before, after)})
        self.assertIsNone(result['iphone_tests'])
        self.assertIn('removed or renamed', result['iphone_full_reasons'][0]['reason'])

    def test_phone_discovery_and_sharding_preserve_every_test_once(self):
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

    def test_phone_scenarios_are_discovered_across_files(self):
        import tempfile
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            directory = root / planner.PHONE_DIRECTORY
            directory.mkdir(parents=True)
            (directory / 'CockpitPhoneUITests.swift').write_text('class Suite {}\n')
            (directory / 'ReportsScenarios.swift').write_text(
                'extension Suite {\n  func testReport() {\n    report()\n  }\n}\n')
            (directory / 'ImportsScenarios.swift').write_text(
                'extension Suite {\n  func testImport() {\n    importFile()\n  }\n}\n')
            self.assertEqual(set(planner.phone_methods(planner.suite_source(root))),
                             {'testReport', 'testImport'})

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
            with self.assertRaisesRegex(SystemExit, 'Stale registries'):
                generator.generate(check=True)
            generator.generate()
            self.assertIn('NewBankSuite.self', path.with_name('IOSuites.swift').read_text())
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

    def test_new_features_need_explicit_dependencies_without_the_legacy_bridge(self):
        import tempfile
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            manifest = root / 'Package.swift'
            template = 'let desktopFeatureDependencies: [String: [Target.Dependency]] = [\n{}\n]\n'
            manifest.write_text(template.format(''))
            with self.assertRaisesRegex(ValueError, 'do not match sources'):
                validator.validate_feature_declarations(root, ['Example'])
            manifest.write_text(template.format('  "Example": ["AppInterface"],'))
            with self.assertRaisesRegex(ValueError, 'must not depend on AppInterface'):
                validator.validate_feature_declarations(root, ['Example'])
            manifest.write_text(template.format('  "Example": [],'))
            with patch.object(validator, 'LEGACY_BRIDGE_FEATURES', frozenset()):
                self.assertEqual(validator.validate_feature_declarations(root, ['Example']), {'Example': set()})

    def test_package_boundary_checks_edges_even_without_source_imports(self):
        def target(name, path, *deps):
            return dict(name=name, path=path, dependencies=[{'byName': [dep, None]} for dep in deps])

        bridge = target('AppInterface', 'src/macOS/AppInterface')
        components = target('DesktopComponents', 'src/macOS/DesktopComponents', 'AppInterface')
        controls = target('DesktopPortfolioControls', 'src/macOS/DesktopComponents/PortfolioControls')
        payments = target('FeaturePayments', 'src/macOS/CockpitApp/Features/Payments', 'DesktopPortfolioControls')
        validator.validate_target_boundaries([bridge, components, controls, payments])
        with self.assertRaisesRegex(ValueError, 'must not depend on AppInterface'):
            validator.validate_target_boundaries([bridge, target('FeaturePayments', payments['path'], 'AppInterface')])
        with self.assertRaisesRegex(ValueError, 'FeaturePayments reaches AppInterface'):
            validator.validate_target_boundaries([
                bridge, components, target('FeaturePayments', payments['path'], 'DesktopComponents')])
        with self.assertRaisesRegex(ValueError, 'DesktopPortfolioControls reaches AppInterface'):
            validator.validate_target_boundaries([
                bridge, components, target('DesktopPortfolioControls', controls['path'], 'DesktopComponents'), payments])
        design = target('DesignSystem', 'src/macOS/CockpitApp/DesignSystem', 'DesktopComponents')
        with self.assertRaisesRegex(ValueError, 'DesignSystem reaches'):
            validator.validate_target_boundaries([bridge, components, design])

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
