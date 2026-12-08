"""Select Mac and iPhone checks for local development and native CI."""
import argparse
from fnmatch import fnmatchcase
import json
import os
import re
import subprocess

from .. import ROOT
from . import phone_impact

TOOLING = 'tools/cockpit_tools'
MAC_BUILD_TOOLS = (
    'tools/build-mac.py', 'tools/native_icon.py', 'tools/native_bundle.py', 'tools/icon.swift',
    *(f'{TOOLING}/macos/{name}' for name in ('build.py', 'bundle.py', 'icon.py', 'icon.swift')),
)
MAC_DMG_TOOLS = ('tools/build-dmg.py', f'{TOOLING}/release/dmg.py')
PHONE_TOOLS = (
    'tools/build-phone.py', 'tools/test-phone.py', 'tools/phone_toolchain.py', 'tools/capture-phone.py',
    f'{TOOLING}/iphone/**',
)
SHARED_ENTRY_TOOLS = ('tools/__init__.py', 'tools/_entry.py', f'{TOOLING}/__init__.py')
MAC_SUITE_INPUTS = (
    'src/macOS/**', 'tests/macOS/**', 'tests/Checks/**', 'tests/Unit/**',
    'tests/Support/ReferenceCases/**', 'tests/Support/BuildProducts/**', *MAC_BUILD_TOOLS,
    'tools/capture-screenshots.py', f'{TOOLING}/macos/capture.py',
    'tools/verify-mac.py', f'{TOOLING}/verification/macos.py', f'{TOOLING}/verification/mac_checks.py',
)
PLATFORM_PATHS = {
    'macos': (
        *MAC_SUITE_INPUTS, *MAC_DMG_TOOLS, 'tools/check-native.py', f'{TOOLING}/verification/native.py',
        'tools/native_checks.py', 'tools/test_native_builds.py', 'tests/Tooling/test_native_builds.py',
    ),
    'iphone': ('src/iOS/**', 'tests/iOS/**', *PHONE_TOOLS),
}
# Candidate reviews run full suites only for paths owned by that suite.
# The Xcode project bundles the two reference files and the license notices.
SHARED_CANDIDATE_INPUTS = (
    'Package.swift', 'src/Shared/**', 'LICENSE', 'NOTICE', 'src/reference/fixtures/synthetic.xml',
    'src/reference/cases/pdf/fintechgroupbank-cash/synthetic-cash.txt',
    *SHARED_ENTRY_TOOLS, f'{TOOLING}/toolchain.py',
)
CANDIDATE_SUITES = {
    'macos': (
        *SHARED_CANDIDATE_INPUTS, *MAC_SUITE_INPUTS, 'src/reference/cases/**', 'src/reference/fixtures/**',
        'ThirdParty/**',
        'tools/check-app-boundaries.py', f'{TOOLING}/verification/app_boundaries.py',
        'tools/generate-*.py', f'{TOOLING}/generation/**', f'{TOOLING}/reference/catalog.py',
        'tools/oracle/upstream.py', 'tools/oracle/upstream.json',
    ),
    'iphone': (*SHARED_CANDIDATE_INPUTS, *PLATFORM_PATHS['iphone']),
    'tooling': ('tools/**', 'tests/Tooling/**', '.github/workflows/**'),
}
PROSE_PATHS = ('README.md', 'docs/QUICKSTART.md', 'docs/images/*.png')
# PortfolioChecks has no dependencies on the app targets. UI-only edits still
# build the Mac app and run every view suite, but need not build this executable.
MAC_APP_PATHS = ('src/macOS/**', 'src/Shared/App/**', 'tests/macOS/**')
PACKAGE_PATHS = (
    '.github/workflows/macOS.yml', 'Package.swift', 'src/macOS/Resources/**',
    'ThirdParty/**', *MAC_BUILD_TOOLS, *MAC_DMG_TOOLS, *SHARED_ENTRY_TOOLS,
    f'{TOOLING}/toolchain.py',
    'tools/release-native.py', 'tools/package-native.py', 'tools/native_release.py', f'{TOOLING}/release/**',
    'tools/oracle/upstream.json', 'LICENSE', 'NOTICE',
)

PHONE_TEST_DIR = 'tests/iOS/CockpitPhoneUITests/'
PHONE_SUITE = PHONE_TEST_DIR + 'CockpitPhoneUITests.swift'
# XCTest methods are declared at class indentation, with any attributes above.
PHONE_METHOD = re.compile(r'(?ms)(?:^  @[^\n]+\n)*^  func (test\w+)\(\)[^\n]*\{\n.*?^  }[ \t]*$')
PHONE_SMOKE = (
    'testPortfolioShowsLoadingBeforeOpening',
    'testGlobalSearchOpensPortfoliosAndTransactionsWithoutExposingHiddenAmounts',
    'testGermanPrivacy',
    'testNewDepositAppearsInTheJournal',
)
PHONE_HOLDINGS = (
    'testHoldingsSearchAndReportSettings',
    'testSecuritiesDirectoryAndDetailOfferHoldingsAndContextualBooking',
    'testOverviewOpensAllHoldingsAndOffersFirstAccount',
)
PHONE_QUOTE_SWITCH = ('testSwitchingPortfoliosDiscardsAnOutstandingQuoteResponse',)
PHONE_QUOTES = PHONE_QUOTE_SWITCH + (
    'testSecurityChartFollowsTouchAndChangesOnlyItsPeriod',
    'testManualQuotesSeparateLatestFromHistory',
    'testHistoricalQuoteCSVRoundTripThroughFiles',
    'testWatchlistQuoteUpdateAndRefreshAfterReopening',
)
PHONE_ACCOUNT_CSV = ('testAccountCSVImportKeepsTheLaunchingAccountLocked',
                     'testAccountCSVImportCanCancelFilesAndRetryWithoutDuplicatingTheBooking')
PHONE_CSV = PHONE_ACCOUNT_CSV + (
    'testNamedCSVTransferAndDuplicateProtection',
    'testMappedCSVImport',
)
PHONE_PDF = ('testAccountPDFImportRoutesBothLegsToTheChosenAccounts',)
PHONE_FLEX = ('testFlexMapsEachSourceAccount',)
PHONE_XML = ('testSampleImportAndReopen', 'testPPXMLRoundTripThroughFilesAndCancelReplacement')
PHONE_DOCUMENTS = (
    'testCloseAndReopenPortfolioFromTheRecentList',
    'testBackupRoundTripThroughFiles',
    'testLinkedPortfolioSavesBackToSelectedFile',
    'testLinkedConflictPreservesExternalBookingAndRecoversLocalBookingAfterRelaunch',
    'testPortfolioExportCanBeCancelledAndRetried',
)
PHONE_OVERVIEW = (
    'testOverviewChartFollowsHorizontalDragAndAllowsVerticalScrolling',
    'testOverviewRemembersReportingPeriodAfterRelaunch',
    'testOverviewRanksHoldingsByComparableValueAndRespectsPrivacy',
    'testOverviewOpensAllHoldingsAndOffersFirstAccount',
)
PHONE_TRANSACTION_LAUNCH = ('testGlobalRecordTransactionOpensFromRiskReportAndReturnsOnCancel',)
PHONE_ANALYSIS = (
    'testPerformanceBenchmarkShowsSharedComparisonChart',
    'testRiskReportShowsSharedScatterAndDrawdown',
    'testPerformanceBreakdownsOpenIncomeAndSecurityDetails',
    'testTradeFiltersAndLinkedBookingsAfterClosingPosition',
) + PHONE_TRANSACTION_LAUNCH
PHONE_LEDGER = (
    'testNewDepositAppearsInTheJournal',
    'testJournalDateRangeAppliesOnlyOnConfirmation',
    'testJournalExportsSelectionAndDeletesSelectedRows',
    'testLedgerReportsAndJournalKeepTheirOwnScope',
    'testLedgerAccountCanBeEditedAndDeletedOnlyWhenUnused',
    'testWeightedAccountGroupIsAvailableToReportsAndJournal',
)
PHONE_BOOKINGS = (
    'testBookingSelectionsKeepLongNamesInOneRowAtAccessibilityTextSize',
    'testNewDepositAppearsInTheJournal',
    'testDuplicateCashBookingAndReverseDelivery',
    'testForeignCurrencyTransferOpensBothLegsAndUndoRestoresThem',
    'testSecuritiesTransferLinksPortfoliosAndProtectsTheDestination',
) + PHONE_TRANSACTION_LAUNCH
PHONE_CURRENCIES = ('testCurrencyHistoryAndConverterUseDownloadedRates',)
PHONE_FRESHNESS = ('testMarketFreshnessShowsTheQuoteDateUsedForValuation',)
PHONE_SECURITY_DISCOVERY = ('testOnlineSecuritySearchDefaultsToYahooAndKeepsSelectedProvider',)
PHONE_MARKET = PHONE_QUOTE_SWITCH + (
    'testIndexCurrencyRepairReviewsAndCorrectsUnbookedYahooIndex',
    'testManuallyAddedSecurityAndProviderQuotes',
    'testWatchlistQuoteUpdateAndRefreshAfterReopening',
) + PHONE_FRESHNESS + PHONE_SECURITY_DISCOVERY
PHONE_IMPORTS = PHONE_CSV + PHONE_PDF + PHONE_FLEX + PHONE_XML

# First match per path. List specific screens before their feature directories.
PHONE_UI = 'src/iOS/CockpitPhoneUI'
PHONE_FEATURE = PHONE_UI + '/Features'
SHARED_APP = 'src/Shared/App'
PORTFOLIO = 'src/Shared/Portfolio'
PHONE_RULES = (
    ((f'{PHONE_FEATURE}/Securities/PhoneHoldings.swift',), PHONE_HOLDINGS),
    ((f'{PHONE_FEATURE}/Securities/PhoneQuoteHistory.swift',
      f'{SHARED_APP}/AppCharts/PriceHistoryChart.swift'), PHONE_QUOTES),
    ((f'{PHONE_FEATURE}/Securities/**', f'{SHARED_APP}/AppPresentation/Securities/**'),
     PHONE_HOLDINGS + PHONE_QUOTES + PHONE_SECURITY_DISCOVERY + (
        'testLongSecurityNameScrollsWithoutMovingHeaderControls',
        'testWatchlistMembershipAndSecurityNavigation',
        'testManuallyAddedSecurityAndProviderQuotes',
        'testPriceLimitAndProtectedSecurityDeletion',
        'testLargeSecurityDirectorySearchAndNavigation',
        'testInactiveSecurityVisibilityFollowsSettings',
        'testSecurityNoteAndStockSplit',
    )),
    ((f'{PORTFOLIO}/PortfolioIO/PDF/**', 'src/Shared/Importers/**',
      f'{SHARED_APP}/AppSession/PDFImportLoader.swift'), PHONE_PDF),
    ((f'{PORTFOLIO}/PortfolioIO/CSV/**', f'{SHARED_APP}/AppPresentation/CSVImportFields.swift'),
     PHONE_CSV + ('testHistoricalQuoteCSVRoundTripThroughFiles',)),
    ((f'{PORTFOLIO}/PortfolioIO/Flex/**',), PHONE_FLEX),
    ((f'{PORTFOLIO}/PortfolioIO/XML/**',), PHONE_XML),
    ((f'{PHONE_FEATURE}/Imports/**', f'{PORTFOLIO}/PortfolioIO/**',
      f'{SHARED_APP}/FeatureState/Imports/**'),
     PHONE_IMPORTS + ('testSecuritiesTransferLinksPortfoliosAndProtectsTheDestination',)),
    ((f'{PHONE_FEATURE}/Accounts/**', f'{SHARED_APP}/AppPresentation/Ledger*.swift'),
     PHONE_LEDGER + PHONE_PDF + PHONE_ACCOUNT_CSV),
    ((f'{PHONE_FEATURE}/Bookings/**', f'{SHARED_APP}/FeatureState/Bookings/**',
      f'{SHARED_APP}/AppPresentation/Bookings/**', f'{PORTFOLIO}/PortfolioCore/Ledger/**'),
     PHONE_BOOKINGS + PHONE_LEDGER),
    ((f'{PHONE_FEATURE}/Analysis/**', f'{SHARED_APP}/FeatureState/Analysis/**',
      f'{PORTFOLIO}/PortfolioCore/Reporting/Performance/**'), PHONE_ANALYSIS + PHONE_OVERVIEW),
    ((f'{PHONE_FEATURE}/Allocation/**', f'{SHARED_APP}/AppPresentation/Allocation/**',
      f'{PORTFOLIO}/PortfolioCore/Reporting/Allocation/**'),
     ('testAllocationKeepsDistributionAndClassificationActionsReachable', 'testClassificationAndRebalancing')),
    ((f'{PHONE_FEATURE}/Currencies/**', f'{SHARED_APP}/AppCharts/CurrencyHistoryChart.swift',
      f'{PORTFOLIO}/PortfolioMarketData/ExchangeRates/**'), PHONE_CURRENCIES),
    ((f'{PHONE_FEATURE}/Payments/**', f'{SHARED_APP}/FeatureState/Payments/**',
      f'{SHARED_APP}/AppCharts/Payment*.swift', f'{PORTFOLIO}/PortfolioCore/**/Payments.swift'),
     ('testPaymentCalendarMatrixCSVAndLinkedBooking',)),
    ((f'{PHONE_FEATURE}/Planning/**', f'{SHARED_APP}/FeatureState/Planning/**',
      f'{PORTFOLIO}/PortfolioCore/Planning/**'), (
        'testAutomaticPurchasePlanRunsOnceWhenReopeningPortfolio',
        'testAutomaticDeliveryWithdrawalAndInterestPlans',
        'testInvestmentPlanGeneratesLinkedBookingAndKeepsItOnDeletion',
        'testSinglePlanMonthCanBeCancelledBookedAndReopened',
    )),
    ((f'{PHONE_FEATURE}/Dashboards/**', f'{SHARED_APP}/AppPresentation/Dashboards/**',
      f'{SHARED_APP}/AppCharts/Dashboard*.swift', f'{PORTFOLIO}/PortfolioCore/Reporting/Dashboard/**'),
     ('testDashboardUsesSavedChartProfileAndLayout',)),
    ((f'{PHONE_FEATURE}/Walkthrough/**',), ('testFirstRunGuideCanBeReplayedAndOpensTheRelevantScreen',)),
    ((f'{PHONE_FEATURE}/Settings/PhonePPAccount.swift',
      f'{PORTFOLIO}/PortfolioMarketData/Authentication/**'),
     ('testPPIDSignInSignOutAndCancel', 'testProviderKeyCanBeStoredAndRemoved')),
    ((f'{PHONE_FEATURE}/Settings/Phone*Quote*.swift', f'{PHONE_FEATURE}/Settings/PhoneMarketData.swift',
      f'{SHARED_APP}/FeatureState/MarketData/**', f'{PORTFOLIO}/PortfolioMarketData/**'), PHONE_MARKET),
    ((f'{PHONE_FEATURE}/Settings/PhoneSettings.swift',), (
        'testBaseCurrencySavesAndPersistsAfterRelaunch', 'testLanguageSettingAppliesImmediatelyAndPersists',
        'testInactiveSecurityVisibilityFollowsSettings', 'testSettingsHideValuesPersistsAndCanBeReversedFromOverview',
        'testProviderKeyCanBeStoredAndRemoved', 'testPrivacyPolicyMovesToPortfolioReportSettings',
    )),
    ((f'{SHARED_APP}/AppPresentation/Settings/SettingsDraft.swift',),
     ('testBaseCurrencySavesAndPersistsAfterRelaunch',)),
    ((f'{PHONE_FEATURE}/Settings/**', f'{SHARED_APP}/AppContracts/AppLanguage.swift'),
     ('testLanguageSettingAppliesImmediatelyAndPersists', 'testInactiveSecurityVisibilityFollowsSettings',
      'testProviderKeyCanBeStoredAndRemoved', 'testGermanPrivacy')),
    ((f'{SHARED_APP}/AppCharts/Overview*.swift', f'{PORTFOLIO}/PortfolioCore/Valuation/**'),
     PHONE_OVERVIEW + PHONE_FRESHNESS),
    ((f'{SHARED_APP}/AppCharts/**',), (
        'testPerformanceBenchmarkShowsSharedComparisonChart',
        'testRiskReportShowsSharedScatterAndDrawdown',
        'testOverviewChartFollowsHorizontalDragAndAllowsVerticalScrolling',
        'testSecurityChartFollowsTouchAndChangesOnlyItsPeriod',
    )),
    ((f'{PHONE_UI}/AppShell/PhoneSearch.swift', f'{SHARED_APP}/AppPresentation/WorkbenchSearchIndex.swift'),
     ('testGlobalSearchOpensPortfoliosAndTransactionsWithoutExposingHiddenAmounts',)),
    ((f'{PHONE_UI}/AppShell/PhoneCSVExport.swift',), ('testJournalExportsSelectionAndDeletesSelectedRows',)),
    ((f'{PHONE_UI}/AppShell/PhoneRootView.swift',),
     PHONE_SMOKE + PHONE_DOCUMENTS + PHONE_XML + PHONE_TRANSACTION_LAUNCH + PHONE_ACCOUNT_CSV),
    ((f'{PHONE_UI}/AppShell/PhoneModel.swift',), PHONE_SMOKE + PHONE_DOCUMENTS + PHONE_QUOTE_SWITCH),
    ((f'{PHONE_UI}/AppShell/PhoneBackupPicker.swift', f'{PHONE_UI}/AppShell/PhoneDocuments.swift',
      f'{SHARED_APP}/AppSession/**', f'{PORTFOLIO}/PortfolioPersistence/**', f'{PORTFOLIO}/CSQLite/**'),
     PHONE_SMOKE + PHONE_DOCUMENTS + PHONE_XML + PHONE_PDF),
    (('src/reference/fixtures/synthetic.xml',), PHONE_SMOKE + PHONE_XML + PHONE_HOLDINGS),
    ((f'{PHONE_UI}/AppShell/**', f'{PHONE_UI}/DesignSystem/**', 'src/iOS/CockpitPhone/**',
      'src/iOS/CockpitPhone.xcodeproj/**', 'src/iOS/CockpitPhone.xcconfig', 'tests/iOS/**',
      *PHONE_TOOLS, 'tools/affected-checks.py', f'{TOOLING}/verification/affected.py',
      'tools/dev.py', f'{TOOLING}/development.py', '.github/workflows/cockpit-issues.yml',
      '.github/workflows/cockpit-review.yml', '.github/workflows/cockpit-iphone.yml',
      '.github/workflows/macOS.yml', 'Package.swift'), PHONE_SMOKE),
)


def matches(path, patterns):
    return any(fnmatchcase(path, pattern) for pattern in patterns)


def candidate_suites(paths):
    # Reference manifests checksum every case file, including its notices.
    inputs = [path for path in paths if not path.endswith('.md') or '/Resources/' in path
              or path.startswith(('src/reference/cases/', 'ThirdParty/'))]
    return [suite for suite, patterns in CANDIDATE_SUITES.items()
            if any(matches(path, patterns) for path in inputs)]


def plan(paths, *, full=False, package=False, platform='both', changed_tests=None):
    if full or package:
        iphone = platform != 'macos'
        return {'macos': platform != 'iphone', 'iphone': iphone, 'package': package,
                'macos_native': platform != 'iphone',
                'iphone_tests': None if iphone else [], 'iphone_unmapped': []}
    if not paths:
        return {'macos': True, 'iphone': True, 'package': False,
                'macos_native': True,
                'iphone_tests': sorted(PHONE_SMOKE), 'iphone_unmapped': []}
    relevant = [path for path in paths if not matches(path, PROSE_PATHS)]
    # Shared and unclassified paths exercise both apps.
    macos = any(not matches(path, PLATFORM_PATHS['iphone']) for path in relevant)
    phone_paths = sorted({path for path in relevant if not matches(path, PLATFORM_PATHS['macos'])})
    tests, unmapped = set(), []
    for path in phone_paths:
        if path == PHONE_SUITE and changed_tests:
            tests.update(changed_tests)
            continue
        for patterns, methods in PHONE_RULES:
            if matches(path, patterns):
                tests.update(methods)
                break
        else:
            unmapped.append(path)
            tests.update(PHONE_SMOKE)
    return {'macos': macos, 'iphone': bool(phone_paths),
            'macos_native': macos and any(not matches(path, MAC_APP_PATHS + PLATFORM_PATHS['iphone'])
                                         for path in relevant),
            'package': macos and any(matches(path, PACKAGE_PATHS) for path in relevant),
            'iphone_tests': sorted(tests), 'iphone_unmapped': unmapped}


def phone_methods(source):
    return {match[1]: match[0] for match in PHONE_METHOD.finditer(source)}


def phone_helpers(source):
    return [line for line in PHONE_METHOD.sub('', source).splitlines() if line.strip()]


def changed_phone_methods(before, after):
    previous = phone_methods(before)
    selected = {name for name, body in phone_methods(after).items() if previous.get(name) != body}
    # Changes outside test methods can affect every test using the helpers.
    if phone_helpers(before) != phone_helpers(after) or not selected:
        selected.update(PHONE_SMOKE)
    return selected


def changed_paths(base, *, cwd=ROOT):
    commands = [['git', 'diff', '--no-renames', '--name-only', '-z']]
    if base:
        commands[0].append(f'{base}...HEAD')
    else:
        commands += [
            ['git', 'diff', '--cached', '--no-renames', '--name-only', '-z'],
            ['git', 'ls-files', '--others', '--exclude-standard', '-z'],
        ]
    return {path for command in commands
            for path in os.fsdecode(subprocess.check_output(command, cwd=cwd)).split('\0') if path}


def source_at(revision, path, *, cwd=ROOT):
    command = ['git', 'ls-tree', '--name-only', revision, '--', path]
    if not subprocess.check_output(command, cwd=cwd):
        return ''
    return subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=cwd, text=True)


def test_sources_at(revision, cwd):
    listing = subprocess.check_output(['git', 'ls-tree', '-rz', '--name-only', revision, '--', PHONE_TEST_DIR],
                                      cwd=cwd)
    paths = [path for path in os.fsdecode(listing).split('\0') if path.endswith('.swift')]
    return phone_impact.TestSources({path: source_at(revision, path, cwd=cwd) for path in paths})


def workflow_controls(cwd):
    """Associate control IDs in feature sources with the existing file-level rules."""
    command = ['git', 'grep', '--no-color', '-z', '-F', '.accessibilityIdentifier(', 'HEAD', '--', PHONE_UI]
    result = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE)
    if result.returncode == 1:  # no control identifiers in this checkout
        return {}
    result.check_returncode()
    by_path = {}
    for line in os.fsdecode(result.stdout).splitlines():
        path, _, source = line.partition('\0')
        by_path.setdefault(path.removeprefix('HEAD:'), set()).update(phone_impact.CONTROL.findall(source))
    by_method = {}
    for path, controls in by_path.items():
        scope = plan([path])
        if not scope['iphone_unmapped']:
            for method in scope['iphone_tests']:
                by_method.setdefault(method, set()).update(controls)
    return by_method


def candidate_phone_tests(paths, base, cwd):
    """Select from the candidate's tests. None delegates the full list to XCTest."""
    inputs = {path for path in paths if 'iphone' in candidate_suites([path])}
    broad = ('Package.swift', 'src/iOS/CockpitPhone.xcodeproj/**', 'src/iOS/*.xcconfig',
             *PHONE_TOOLS, *SHARED_ENTRY_TOOLS)
    if not inputs or any(matches(path, broad) for path in inputs):
        return None

    suite_files = {path for path in inputs if path.startswith(PHONE_TEST_DIR) and path.endswith('.swift')}
    app_files = inputs - suite_files
    plans = {path: plan([path]) for path in app_files}
    if any(scope['iphone_unmapped'] for scope in plans.values()):
        return None
    suite = test_sources_at('HEAD', cwd)
    if not suite.supported or not suite.tests:
        return None
    baseline = subprocess.check_output(['git', 'merge-base', base, 'HEAD'], cwd=cwd, text=True).strip()
    selected = set()
    if suite_files:
        changed = suite.changed_tests(test_sources_at(baseline, cwd))
        if changed is None:
            return None
        selected.update(changed)

    # Existing workflow mappings also cover interactions with no stable UI ID
    # (file pickers, system dialogs, and financial behavior in shared modules).
    registered = {name for _, methods in PHONE_RULES for name in methods} & suite.tests
    inferred = suite.tests - registered
    feature_ids = workflow_controls(cwd) if inferred and app_files else {}
    known_ids = {key for name in registered for key in suite.identifiers[name]}
    known_ids.update(key for controls in feature_ids.values() for key in controls)
    for path, scope in plans.items():
        workflows = set(scope['iphone_tests']) & suite.tests
        if not workflows:
            return None
        ids = {key for name in workflows for key in suite.identifiers[name]}
        ids.update(key for name in workflows for key in feature_ids.get(name, ()))
        if path.startswith(PHONE_UI + '/') and path.endswith('.swift'):
            before = source_at(baseline, path, cwd=cwd)
            after = source_at('HEAD', path, cwd=cwd)
            changed_views = phone_impact.changed_controls(before, after)
            matches_by_view = [{name for name in workflows if suite.identifiers[name] & controls}
                               for controls in changed_views]
            if matches_by_view and all(matches_by_view):
                workflows = set.union(*matches_by_view)
                ids = set.union(*changed_views)
            else:
                ids.update(phone_impact.CONTROL.findall(before))
                ids.update(phone_impact.CONTROL.findall(after))
        selected.update(workflows)
        for name in inferred:
            anchors = suite.identifiers[name]
            if anchors & ids or not anchors & known_ids:
                selected.add(name)
    return sorted(selected) or None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--candidate', action='store_true', help='List full PR review suites for the current checkout')
    parser.add_argument('--base', help='Compare committed changes with this base')
    parser.add_argument('--full', action='store_true')
    parser.add_argument('--package', action='store_true', help='Require checks and a release disk image')
    parser.add_argument('--platform', choices=('both', *PLATFORM_PATHS), default='both')
    parser.add_argument('paths', nargs='*')
    args = parser.parse_args()
    if args.platform != 'both' and (not args.full or args.package and args.platform == 'iphone'):
        parser.error('Use --platform with --full; --package requires macOS.')
    if args.base and args.paths:
        parser.error('Choose either --base or explicit paths.')
    if args.candidate:
        if args.full or args.package or args.platform != 'both':
            parser.error('--candidate selects suites from changed paths.')
        print(json.dumps(candidate_suites(args.paths or changed_paths(args.base, cwd=None))))
        return
    paths = args.paths or ([] if args.full or args.package else changed_paths(args.base))
    changed_tests = None
    if PHONE_SUITE in paths and not args.paths:
        if args.base:
            before = subprocess.check_output(['git', 'merge-base', args.base, 'HEAD'], cwd=ROOT, text=True).strip()
            after = source_at('HEAD', PHONE_SUITE)
        else:
            before = 'HEAD'
            suite = ROOT / PHONE_SUITE
            after = suite.read_text() if suite.is_file() else ''
        changed_tests = changed_phone_methods(source_at(before, PHONE_SUITE), after)
    print(json.dumps(plan(paths, full=args.full, package=args.package, platform=args.platform,
                          changed_tests=changed_tests)))
