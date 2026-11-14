# Contributor recipes

Start with [development](development.md), the [target map](architecture.md#source-layout)
and the closest `AGENTS.md`. Run the commands from the repository root. You can
run them yourself or explicitly ask an agent to run the scope you need. See the
[manual execution policy](development.md#manual-execution-policy) and
[how to select platform coverage](verification.md#select-checks-for-a-change).

Before changing financial rules or import behavior, consult the
[retained pinned PP source](../../tools/oracle/README.md#retain-the-pinned-source)
and the [recorded reference cases](../../src/reference/README.md). The
[upstream pin](../../tools/oracle/upstream.json) identifies the revision. Record a
missing comparison as pending. Running the original JAR requires a separate
explicit request. The focused commands below exercise Cockpit using fixtures
and existing assertions.

## Change a report calculation

For a benchmark that starts after the reporting period opens, keep date alignment
and return calculations in `PortfolioCore`'s [Benchmark.swift](../../src/Shared/Portfolio/PortfolioCore/Reporting/Performance/Benchmark.swift).
Use the [shared report request](../../src/Shared/App/AppPresentation/Analysis/ReportAnalysisRequest.swift)
for scope and period preparation through [the AnalysisState benchmark entry point](../../src/Shared/App/FeatureState/Analysis/BenchmarkReportRequest.swift).
The [Mac analysis page](../../src/macOS/CockpitApp/Features/Analysis/Views/AnalysisPages.swift)
and [iPhone benchmark page](../../src/iOS/CockpitPhoneUI/Features/Analysis/PhoneBenchmark.swift)
call the shared calculation and render the shared chart.

Start with the [public late benchmark case](../../src/reference/cases/performance/benchmark-late/case.json),
which pairs portfolio XML with recorded PP boundaries and returns. Maintain the
[native assertions](../../tests/Checks/Core/CoreChecks.swift) for the calculation
and the [saved chart profile check](../../tests/macOS/ViewChecks/Dashboards/CheckSavedChartProfileEditor.swift)
for the first and last plotted dates and final plotted return.

```sh
PP_CHECK_SUITES=core.core python3 tools/check-native.py
PP_VIEW_SUITES=view.shared.services,dashboards.savedchartprofileeditor python3 tests/macOS/ViewChecks/check.py
python3 tools/test-phone.py --create --only testPerformanceBenchmarkShowsSharedComparisonChart
```

The native suite includes the late start calculation among other Core cases. The
Mac command checks account versus client scope with an invented benchmark and the
saved profile against the late benchmark case headlessly.
The iPhone scenario uses the [bundled synthetic portfolio](../../src/reference/fixtures/synthetic.xml)
to check benchmark selection and chart display.

## Add a PDF adapter

Use the [Comdirect dividend parser](../../src/Shared/Importers/PDF/Comdirect/ComdirectDividend.swift)
in `PDFAdapters` as an example. `PortfolioIO` assembles selected statements into
an [import batch](../../src/Shared/Portfolio/PortfolioIO/Import/ImportBatch.swift)
that both apps can review. Follow the [adapter guide](../../src/Shared/Importers/PDF/AGENTS.md)
for registration and dispatch, and [verification](verification.md#maintain-checks-and-reference-cases)
for maintaining the check registry and reference catalog when their inputs change.

The [public Comdirect case](../../src/reference/cases/pdf/comdirect/case.json)
contains `comdirect-Dividende11.txt`, `comdirect-SteuerbehandlungVonDividende11.txt`
and the original batch results. Use the [Comdirect checks](../../tests/Checks/IO/PDF/Adapters/Comdirect/ComdirectChecks.swift)
as a model for matching both statements, preserving the transaction's units and
source files, and rejecting ambiguous matches.

```sh
PP_CHECK_SUITES=io.pdf.comdirect python3 tools/check-native.py
```

That suite starts with extracted text. For review changes, the Mac headless
case exercises PDFKit extraction and file selection; the iPhone scenario checks
account routing. Both use different fixtures from the Comdirect pair.

```sh
PP_VIEW_SUITES=imports.pdfimportreview python3 tests/macOS/ViewChecks/check.py
python3 tools/test-phone.py --create --only testAccountPDFImportRoutesBothLegsToTheChosenAccounts
```

## Add a feature on both platforms

Follow the [feature setup guide](development.md#add-a-feature) for target
dependencies and composition. Use the [workflow inventory](workflow-coverage.md)
to identify the Mac and iPhone entry points and the scenarios to maintain.

## Add a dashboard widget

1. Extend catalog/configuration and report assembly under
   `src/Shared/App/AppPresentation/Dashboards/`.
2. Keep calculations in PortfolioCore and reusable plots in AppCharts.
3. Update both dashboard editors and views. Preserve unknown configuration fields.
4. Add a public reference case where financial behavior changes, plus report checks
   under `tests/macOS/ViewChecks/` and the appropriate iPhone scenario.

## Add a quote provider

Use the [Finnhub and Nasdaq Data Link (Quandl) adapter](../../src/Shared/Portfolio/PortfolioMarketData/Quotes/Providers/FinnhubQuandlQuotes.swift)
in `PortfolioMarketData` as an example for historical and latest quotes. Keep
transport and parsing in that target. Put shared configuration and update behavior
in [MarketDataState](../../src/Shared/App/FeatureState/MarketData/README.md), and
update the [Mac editor](../../src/macOS/DesktopComponents/EntityEditor.swift) and
[iPhone form](../../src/iOS/CockpitPhoneUI/Features/Securities/PhoneQuoteSourceForm.swift)
when a provider needs new fields. Follow the [provider guide](../../src/Shared/Portfolio/PortfolioMarketData/AGENTS.md)
for credentials and diagnostics.

The [public Finnhub/Quandl case](../../src/reference/cases/market/finnhub-quandl-fixtures/case.json)
pairs response fixtures with the original parser results. The
[native suite](../../tests/Checks/MarketData/FinnhubQuandlChecks.swift) also
uses injected transport to check request construction, malformed responses and
credential redaction.

```sh
PP_CHECK_SUITES=market.finnhubquandl python3 tools/check-native.py
```

Report fixture and simulated transport results separately from any live-service
or app workflow checks.

## Handoff

Report changed areas, preserved platform differences, pending comparisons and the
exact checks performed. Tests and builds not requested are reported as not run.
