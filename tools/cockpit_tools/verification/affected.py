"""Select Mac and iPhone checks for local development and native CI."""
import argparse
from fnmatch import fnmatchcase
import json
import re
import subprocess

from .. import ROOT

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
PLATFORM_PATHS = {
    'macos': (
        'src/macOS/**', 'tests/macOS/**', 'tests/Checks/**', 'tests/Unit/**',
        'tests/Support/ReferenceCases/**', *MAC_BUILD_TOOLS, *MAC_DMG_TOOLS,
        'tools/check-native.py', f'{TOOLING}/verification/native.py',
        'tools/capture-screenshots.py', f'{TOOLING}/macos/capture.py',
        'tools/verify-mac.py', f'{TOOLING}/verification/macos.py',
        'tools/native_checks.py', f'{TOOLING}/verification/mac_checks.py',
        'tools/test_native_builds.py', 'tests/Tooling/test_native_builds.py', 'tests/Support/BuildProducts/**',
        '.github/workflows/macOS.yml',
    ),
    'iphone': (
        'src/iOS/**', 'tests/iOS/**', *PHONE_TOOLS, '.github/workflows/iOS-iPhone.yml',
    ),
}
PROSE_PATHS = ('*.md', 'docs/images/*.png')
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

PHONE_DIRECTORY = 'tests/iOS/CockpitPhoneUITests'
PHONE_SUITE = PHONE_DIRECTORY + '/CockpitPhoneUITests.swift'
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
PHONE_QUOTES = (
    'testSecurityChartFollowsTouchAndChangesOnlyItsPeriod',
    'testManualQuotesSeparateLatestFromHistory',
    'testHistoricalQuoteCSVRoundTripThroughFiles',
    'testWatchlistQuoteUpdateAndRefreshAfterReopening',
)
PHONE_CSV = (
    'testNamedCSVTransferAndDuplicateProtection',
    'testMappedCSVImport',
    'testAccountCSVImportKeepsTheLaunchingAccountLocked',
)
PHONE_PDF = ('testAccountPDFImportRoutesBothLegsToTheChosenAccounts',)
PHONE_FLEX = ('testFlexMapsEachSourceAccount',)
PHONE_XML = ('testSampleImportAndReopen', 'testPPXMLRoundTripThroughFilesAndCancelReplacement')
PHONE_DOCUMENTS = (
    'testCloseAndReopenPortfolioFromTheRecentList',
    'testBackupRoundTripThroughFiles',
    'testLinkedPortfolioSavesBackToSelectedFile',
    'testPortfolioExportCanBeCancelledAndRetried',
)
PHONE_OVERVIEW = (
    'testOverviewChartFollowsHorizontalDragAndAllowsVerticalScrolling',
    'testOverviewRemembersReportingPeriodAfterRelaunch',
    'testOverviewRanksHoldingsByComparableValueAndRespectsPrivacy',
    'testOverviewOpensAllHoldingsAndOffersFirstAccount',
)
PHONE_ANALYSIS = (
    'testPerformanceBenchmarkShowsSharedComparisonChart',
    'testRiskReportShowsSharedScatterAndDrawdown',
    'testPerformanceBreakdownsOpenIncomeAndSecurityDetails',
    'testTradeFiltersAndLinkedBookingsAfterClosingPosition',
)
PHONE_LEDGER = (
    'testNewDepositAppearsInTheJournal',
    'testJournalDateRangeAppliesOnlyOnConfirmation',
    'testJournalExportsSelectionAndDeletesSelectedRows',
    'testLedgerReportsAndJournalKeepTheirOwnScope',
    'testLedgerAccountCanBeEditedAndDeletedOnlyWhenUnused',
    'testWeightedAccountGroupIsAvailableToReportsAndJournal',
)
PHONE_BOOKINGS = (
    'testNewDepositAppearsInTheJournal',
    'testDuplicateCashBookingAndReverseDelivery',
    'testForeignCurrencyTransferOpensBothLegsAndUndoRestoresThem',
    'testSecuritiesTransferLinksPortfoliosAndProtectsTheDestination',
)
PHONE_CURRENCIES = ('testCurrencyHistoryAndConverterUseDownloadedRates',)
PHONE_FRESHNESS = ('testMarketFreshnessShowsTheQuoteDateUsedForValuation',)
PHONE_SECURITY_DISCOVERY = ('testOnlineSecuritySearchDefaultsToYahooAndKeepsSelectedProvider',)
PHONE_MARKET = (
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
PHONE_TEST_PATHS = ('tests/iOS/**',)
PHONE_RISK_PATHS = ('src/iOS/**', 'src/Shared/**')
PHONE_RULES = (
    ((f'{PHONE_UI}/AppShell/PhoneModel+Documents.swift',), PHONE_DOCUMENTS + PHONE_XML),
    ((f'{PHONE_UI}/AppShell/PhoneModel+Imports.swift',), PHONE_IMPORTS),
    ((f'{PHONE_UI}/AppShell/PhoneModel+MarketData.swift',
      f'{SHARED_APP}/FeatureState/MarketData/MarketDataCoordinator.swift'), PHONE_MARKET + PHONE_CURRENCIES),
    ((f'{PHONE_UI}/AppShell/PhoneModel+Reporting.swift',), PHONE_OVERVIEW + PHONE_ANALYSIS),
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
    ((f'{PORTFOLIO}/PortfolioIO/CSV/**', f'{SHARED_APP}/AppPresentation/Imports/CSVImportFields.swift'),
     PHONE_CSV + ('testHistoricalQuoteCSVRoundTripThroughFiles',)),
    ((f'{PORTFOLIO}/PortfolioIO/Flex/**',), PHONE_FLEX),
    ((f'{PORTFOLIO}/PortfolioIO/XML/**',), PHONE_XML),
    ((f'{PHONE_FEATURE}/Imports/**', f'{PORTFOLIO}/PortfolioIO/**',
      f'{SHARED_APP}/FeatureState/Imports/**', f'{SHARED_APP}/AppPresentation/Imports/**'),
     PHONE_IMPORTS + ('testSecuritiesTransferLinksPortfoliosAndProtectsTheDestination',)),
    ((f'{PHONE_FEATURE}/Accounts/**', f'{SHARED_APP}/AppPresentation/Accounts/**'),
     PHONE_LEDGER + PHONE_PDF + ('testAccountCSVImportKeepsTheLaunchingAccountLocked',)),
    ((f'{PHONE_FEATURE}/Bookings/**', f'{SHARED_APP}/FeatureState/Bookings/**',
      f'{SHARED_APP}/AppPresentation/Bookings/**', f'{PORTFOLIO}/PortfolioCore/Ledger/**'),
     PHONE_BOOKINGS + PHONE_LEDGER),
    ((f'{PHONE_FEATURE}/Analysis/PhoneAdvancedReports.swift',), PHONE_ANALYSIS + PHONE_OVERVIEW + (
        'testClassificationAndRebalancing', 'testInvestmentPlanGeneratesLinkedBookingAndKeepsItOnDeletion',
    )),
    ((f'{PHONE_FEATURE}/Analysis/**', f'{SHARED_APP}/FeatureState/Analysis/**', f'{SHARED_APP}/AppPresentation/Analysis/**',
      f'{PORTFOLIO}/PortfolioCore/Reporting/Performance/**'), PHONE_ANALYSIS + PHONE_OVERVIEW),
    ((f'{PHONE_FEATURE}/Allocation/**', f'{SHARED_APP}/AppPresentation/Allocation/**',
      f'{PORTFOLIO}/PortfolioCore/Reporting/Allocation/**'), ('testClassificationAndRebalancing',)),
    ((f'{PHONE_FEATURE}/Currencies/**', f'{SHARED_APP}/AppPresentation/Currencies/**', f'{SHARED_APP}/AppCharts/CurrencyHistoryChart.swift',
      f'{PORTFOLIO}/PortfolioMarketData/ExchangeRates/**'), PHONE_CURRENCIES),
    ((f'{PHONE_FEATURE}/Payments/**', f'{SHARED_APP}/FeatureState/Payments/**', f'{SHARED_APP}/AppPresentation/Payments/**',
      f'{SHARED_APP}/AppCharts/Payment*.swift', f'{PORTFOLIO}/PortfolioCore/**/Payments.swift'),
     ('testPaymentCalendarMatrixCSVAndLinkedBooking',)),
    ((f'{PHONE_FEATURE}/Planning/**', f'{SHARED_APP}/FeatureState/Planning/**', f'{SHARED_APP}/AppPresentation/Planning/**',
      f'{PORTFOLIO}/PortfolioCore/Planning/**'), (
        'testAutomaticPurchasePlanRunsOnceWhenReopeningPortfolio',
        'testAutomaticDeliveryWithdrawalAndInterestPlans',
        'testInvestmentPlanGeneratesLinkedBookingAndKeepsItOnDeletion',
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
    ((f'{PHONE_FEATURE}/Settings/**', f'{SHARED_APP}/AppContracts/AppLanguage.swift'),
     ('testLanguageSettingAppliesAfterRelaunch', 'testInactiveSecurityVisibilityFollowsSettings',
      'testProviderKeyCanBeStoredAndRemoved', 'testGermanPrivacy')),
    ((f'{SHARED_APP}/AppCharts/Overview*.swift', f'{PORTFOLIO}/PortfolioCore/Valuation/**'),
     PHONE_OVERVIEW + PHONE_FRESHNESS),
    ((f'{PHONE_UI}/AppShell/PhoneSearch.swift', f'{SHARED_APP}/AppPresentation/WorkbenchSearchIndex.swift'),
     ('testGlobalSearchOpensPortfoliosAndTransactionsWithoutExposingHiddenAmounts',)),
    ((f'{PHONE_UI}/AppShell/PhoneCSVExport.swift',), ('testJournalExportsSelectionAndDeletesSelectedRows',)),
    ((f'{PHONE_UI}/AppShell/PhoneRootView.swift',), PHONE_SMOKE + PHONE_DOCUMENTS + PHONE_XML),
    ((f'{PHONE_UI}/AppShell/PhoneBackupPicker.swift', f'{PHONE_UI}/AppShell/PhoneDocuments.swift',
      f'{SHARED_APP}/AppSession/DocumentSession.swift', f'{SHARED_APP}/AppSession/LinkedPortfolioFile.swift',
      f'{SHARED_APP}/AppSession/PortfolioCatalog.swift',
      f'{PORTFOLIO}/PortfolioPersistence/**', f'{PORTFOLIO}/CSQLite/**'),
     PHONE_SMOKE + PHONE_DOCUMENTS + PHONE_XML + PHONE_PDF),
    (('src/reference/fixtures/synthetic.xml',), PHONE_SMOKE + PHONE_XML + PHONE_HOLDINGS),
    ((*PHONE_TOOLS, 'tools/affected-checks.py', f'{TOOLING}/verification/affected.py',
      'tools/dev.py', f'{TOOLING}/development.py', '.github/workflows/iOS-iPhone.yml',
      'Package.swift'), PHONE_SMOKE),
)


def matches(path, patterns):
    return any(fnmatchcase(path, pattern) for pattern in patterns)


def explanation(path, reason):
    return {'path': path, 'reason': reason}


def plan(paths, *, full=False, package=False, platform='both', phone_test_changes=None):
    if full or package:
        iphone = platform != 'macos'
        reason = 'Release packaging requests full iPhone coverage.' if package else 'Full verification was requested.'
        return {'macos': platform != 'iphone', 'iphone': iphone, 'package': package,
                'macos_native': platform != 'iphone',
                'iphone_tests': None if iphone else [], 'iphone_unmapped': [],
                'iphone_test_reasons': {}, 'iphone_full_reasons': [explanation(None, reason)] if iphone else []}
    if not paths:
        return {'macos': True, 'iphone': True, 'package': False,
                'macos_native': True,
                'iphone_tests': sorted(PHONE_SMOKE), 'iphone_unmapped': [],
                'iphone_test_reasons': {
                    method: [explanation(None, 'No changed paths; run the default iPhone smoke scenarios.')]
                    for method in sorted(PHONE_SMOKE)},
                'iphone_full_reasons': []}
    relevant = sorted({path for path in paths if not matches(path, PROSE_PATHS)})
    # Shared and unclassified paths exercise both apps.
    macos = any(not matches(path, PLATFORM_PATHS['iphone']) for path in relevant)
    phone_paths = [path for path in relevant if not matches(path, PLATFORM_PATHS['macos'])]
    test_reasons, unmapped, full_reasons = {}, [], []

    def select(methods, reason):
        for method in sorted(set(methods)):
            test_reasons.setdefault(method, []).append(explanation(path, reason))

    for path in phone_paths:
        if matches(path, PHONE_TEST_PATHS):
            methods, reason = (phone_test_changes or {}).get(path, (
                (), 'The iPhone UI test file or configuration changed without a scenario-level source comparison.'))
            if reason:
                full_reasons.append(explanation(path, reason))
            else:
                select(methods, 'The XCTest method was added or edited in this file.')
            continue
        for patterns, methods in PHONE_RULES:
            pattern = next((item for item in patterns if fnmatchcase(path, item)), None)
            if pattern:
                select(methods, f'iPhone workflow mapping: {pattern}')
                break
        else:
            unmapped.append(path)
            if matches(path, PHONE_RISK_PATHS):
                full_reasons.append(explanation(path, 'No workflow mapping limits the impact of this iPhone or shared source path.'))
            else:
                select(PHONE_SMOKE, 'Unmapped repository path outside iPhone and shared sources; run baseline smoke coverage.')
    return {'macos': macos, 'iphone': bool(phone_paths),
            'macos_native': macos and any(not matches(path, MAC_APP_PATHS + PLATFORM_PATHS['iphone'])
                                         for path in relevant),
            'package': macos and any(matches(path, PACKAGE_PATHS) for path in relevant),
            'iphone_tests': None if full_reasons else sorted(test_reasons), 'iphone_unmapped': unmapped,
            'iphone_test_reasons': {} if full_reasons else dict(sorted(test_reasons.items())),
            'iphone_full_reasons': full_reasons}


def phone_methods(source):
    return {match[1]: match[0] for match in PHONE_METHOD.finditer(source)}


def changed_phone_methods(before, after):
    if before is None or after is None:
        return (), 'An iPhone UI test source file was added or removed; its effect cannot be limited to edited scenarios.'
    previous = phone_methods(before)
    current = phone_methods(after)
    if previous.keys() - current.keys():
        return (), 'An XCTest method was removed or renamed; run all remaining scenarios.'
    if PHONE_METHOD.sub('', before) != PHONE_METHOD.sub('', after):
        return (), 'Source outside XCTest methods changed; shared setup or helpers may affect every scenario.'
    selected = {name for name, body in current.items() if previous.get(name) != body}
    if not selected:
        return (), 'No edited XCTest methods could be isolated from the changed iPhone UI test file.'
    return selected, None


def changed_paths(base):
    commands = [['git', 'diff', '--no-renames', '--name-only', '-z']]
    if base:
        commands[0].append(f'{base}...HEAD')
    else:
        commands += [
            ['git', 'diff', '--cached', '--no-renames', '--name-only', '-z'],
            ['git', 'ls-files', '--others', '--exclude-standard', '-z'],
        ]
    return {path for command in commands
            for path in subprocess.check_output(command, cwd=ROOT).decode().split('\0') if path}


def suite_source(root=None):
    root = ROOT if root is None else root
    return '\n'.join(path.read_text() for path in sorted((root / PHONE_DIRECTORY).glob('*.swift')))


def suite_at(revision, paths):
    present = subprocess.check_output(
        ['git', '--literal-pathspecs', 'ls-tree', '-rz', '--name-only', revision, '--', *paths],
        cwd=ROOT).decode().split('\0')
    return {path: subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=ROOT, text=True)
            for path in present if path}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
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
    paths = args.paths or ([] if args.full or args.package else changed_paths(args.base))
    test_paths = sorted(path for path in paths if path.startswith(PHONE_DIRECTORY + '/') and path.endswith('.swift'))
    test_changes = {}
    if test_paths and not (args.paths or args.full or args.package):
        if args.base:
            base = subprocess.check_output(['git', 'merge-base', args.base, 'HEAD'], cwd=ROOT, text=True).strip()
            after = suite_at('HEAD', test_paths)
        else:
            base = 'HEAD'
            after = {path: (ROOT / path).read_text() for path in test_paths if (ROOT / path).is_file()}
        before = suite_at(base, test_paths)
        test_changes = {path: changed_phone_methods(before.get(path), after.get(path)) for path in test_paths}
    print(json.dumps(plan(paths, full=args.full, package=args.package, platform=args.platform,
                          phone_test_changes=test_changes)))
