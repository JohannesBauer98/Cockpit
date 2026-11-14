import AppPresentation
import AnalysisState
import PaymentsState
import ReferenceCases
@testable import CockpitApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

struct IntegratedViewScenario: ViewCheckSuite {
  static let name = "integration.views"
  static func run() async throws {
try require(AppLanguage.current == .german, "The German interface is active")
count += try await runDataFreshnessChecks()
try require(DataFreshnessStatus.current.title == "Daten sind aktuell", "Freshness has German localization")
try require(AppSection.settings.title == "Einstellungen", "German navigation title")
try require(L10n.text("Unknown key") == "Unknown key", "German catalog falls back to English source copy")
try require(L10n.text("All Time", key: "period.all") == "Gesamt", "German catalog supports context keys")

let firstChartDate = Date(timeIntervalSinceReferenceDate: 0)
let lastChartDate = Date(timeIntervalSinceReferenceDate: 300)
let sparseChartDates = [firstChartDate, lastChartDate]
try require(
  nearestChartValue(to: firstChartDate.addingTimeInterval(80), in: sparseChartDates) == firstChartDate
    && nearestChartValue(to: firstChartDate.addingTimeInterval(220), in: sparseChartDates)
      == lastChartDate,
  "Selection snaps to the nearest point between irregular quote dates")
var chartSelection = ChartSelection<Date>()
chartSelection.hover(firstChartDate)
try require(chartSelection.value == firstChartDate, "The pointer selects a chart value")
chartSelection.togglePin(firstChartDate)
chartSelection.hover(lastChartDate)
chartSelection.hover(nil)
try require(chartSelection.value == firstChartDate, "A pinned value survives pointer movement")
chartSelection.togglePin(firstChartDate)
chartSelection.hover(nil)
try require(chartSelection.value == nil, "A second click unpins the selection")

let chartAmounts = [-240.0, 0, 120]
let trendScale = chartTrendScale(chartAmounts)
let scaledAmounts = chartAmounts.map { $0 * 100 }
try require(
  chartAmounts.map { $0 / trendScale } == [-1, 0, 0.5]
    && scaledAmounts.map { $0 / chartTrendScale(scaledAmounts) } == [-1, 0, 0.5]
    && chartTrendScale([0, .nan, .infinity]) == 1,
  "Relative chart values retain signs and proportions at any scale")

try checkSidebarLayout()
try checkAssetVisibility()
try checkTaxonomyPresentation()

try require(DashboardWidgetKind.allCases.count == 63, "The widget catalog is complete")

try require(DashboardDataSeriesKind.allCases.count == 14, "The data series catalog is complete")
try require(DashboardClientSeries.allCases.count == 20, "The client data series catalog is complete")
try require(
  DashboardDataSeriesKind.parse("[+]Portfolio-PreTax-demo")?.kind == .portfolioWithAccountPretax,
  "Specific prefixes take precedence")
try require(
  DashboardScope.resolve("Client-PreTax-totals") == nil,
  "The unsupported pre-tax series is excluded")

let cashDefaults = BookingDefaults(
  lookupDocument, context: BookingContext(owner: .account(dollarAccount.id), type: "DIVIDENDS"))
try require(
  cashDefaults.ownerType == "account" && cashDefaults.ownerId == dollarAccount.id
    && cashDefaults.type == "DIVIDENDS" && cashDefaults.currency == "USD"
    && cashDefaults.peerAccountId.isEmpty,
  "An account journal supplies the account, currency, and transaction type")
let depotDefaults = BookingDefaults(
  lookupDocument, context: BookingContext(owner: .portfolio(secondPortfolio.id), type: "SELL"))
try require(
  depotDefaults.ownerType == "portfolio" && depotDefaults.ownerId == secondPortfolio.id
    && depotDefaults.type == "SELL" && depotDefaults.currency == "USD"
    && depotDefaults.peerAccountId == dollarAccount.id,
  "A brokerage journal supplies the portfolio and settlement account")
let scopedDefaults = BookingDefaults(lookupDocument, context: BookingContext(type: "INTEREST"))
let unsupportedDefaults = BookingDefaults(
  lookupDocument, context: BookingContext(owner: .account(euroAccount.id), type: "TRANSFER_IN"))
try require(
  scopedDefaults.ownerType == "account" && scopedDefaults.type == "INTEREST"
    && unsupportedDefaults.ownerId == euroAccount.id && unsupportedDefaults.type == "DEPOSIT",
  "Transaction filters select the appropriate scopes and allowed types")
try require(
  editableTransaction(cashTrade, in: lookupDocument) == portfolioTrade,
  "The cash leg of a purchase links to its brokerage transaction")
let searchIndex = WorkbenchSearchIndex(
  document: lookupDocument,
  sections: [
    WorkbenchSearchSection(id: "overview", title: "Übersicht", icon: "square.grid.2x2"),
    WorkbenchSearchSection(
      id: "transfer", title: "Import & Export", icon: "doc", keywords: ["Sicherung", "XML"]),
  ])
try require(
  searchIndex.results(matching: "").map(\.id) == [.section("overview"), .section("transfer")]
    && searchIndex.results(matching: "sicherung").first?.id == .section("transfer"),
  "Global search offers views and synonyms")
try require(
  searchIndex.results(matching: "apfel").first?.id == .security("sec")
    && searchIndex.results(matching: "US1234567890").first?.id == .security("sec")
    && searchIndex.results(matching: "Dollarreserve").first?.id == .account(dollarAccount.id)
    && searchIndex.results(matching: "reise depot").first?.id == .portfolio(secondPortfolio.id),
  "Global search prioritizes reference data and finds securities without diacritics")
let transactionMatches = searchIndex.results(matching: "kauf appl 2025-01-02 reise")
try require(
  Set(transactionMatches.map(\.id)) == [.transaction("cashBuy"), .transaction("portfolioBuy")]
    && searchIndex.results(matching: "unbekannter Name").isEmpty,
  "Global search matches transactions across multiple fields")
let privateSearchIndex = WorkbenchSearchIndex(
  document: lookupDocument, sections: [], hidesFinancialValues: true)
let privateTransactions = privateSearchIndex.results(matching: "kauf appl")
try require(
  Set(privateTransactions.map(\.id)) == [.transaction("cashBuy"), .transaction("portfolioBuy")]
    && privateTransactions.allSatisfy {
      !$0.subtitle.contains("100") && !$0.subtitle.contains("Teilposition")
    },
  "Search hides masked amounts and notes and preserves navigation")
try require(
  !searchIndex.results(matching: "100").isEmpty
    && privateSearchIndex.results(matching: "100").isEmpty
    && privateSearchIndex.results(matching: "Teilposition").isEmpty,
  "Search results do not reveal masked amounts or notes")
try require(
  discoveryCurrency("USD") == "USD" && discoveryCurrency(nil) == nil
    && discoveryCurrency("GBp") == nil && discoveryCurrency("EUR ") == nil,
  "A search result without a clear quote currency requires an explicit choice")
var duplicateDocument = lookupDocument
duplicateDocument.securities.append(
  Security(
    id: "other", name: "Andere Notierung", currency: "EUR",
    isin: "DE1234567890", ticker: "APPL"))
let duplicates = securityDuplicates(isin: " us1234567890 ", ticker: "appl", in: duplicateDocument)
try require(
  duplicates.map(\.id) == ["sec", "other"]
    && duplicates.first?.matchingFields == "ISIN und Ticker"
    && duplicates.last?.matchingFields == "Ticker"
    && securityDuplicates(isin: nil, ticker: "", in: duplicateDocument).isEmpty,
  "Online search distinguishes existing ISIN and ticker matches")



let referenceDate = WorkbenchFormat.day("2025-03-12")!
let exactTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "09:43:27.123456789", preserving: "2025-03-01T09:43:27.123456789")
try require(exactTime == "2025-03-12T09:43:27.123456789", "Changing the date preserves the original time")
let equivalentTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "09:43:00", preserving: "2025-03-01T09:43")
try require(equivalentTime == "2025-03-12T09:43", "An equivalent time retains its original format")
let amendedTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "09:44:25,6", preserving: "2025-03-01T09:43")
try require(amendedTime == "2025-03-12T09:44:25.6", "An edited time retains seconds")
let removedTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "", preserving: "2025-03-01T09:43:00.001")
try require(removedTime == "2025-03-12", "The time can be cleared explicitly")
let newTime = try WorkbenchFormat.transactionDate(referenceDate, time: "08:07")
try require(newTime == "2025-03-12T08:07:00", "A new time without seconds is saved")
let blankTime = try WorkbenchFormat.transactionDate(referenceDate, time: "")
try require(blankTime == "2025-03-12", "A new time is optional")
let invalidTime = try? WorkbenchFormat.transactionDate(referenceDate, time: "24:00")
try require(invalidTime == nil, "Invalid times are rejected")

let fxPair = ForeignGrossDraft.pair(type: "BUY", securityCurrency: "USD", bookingCurrency: "eur")
try require(
  fxPair == CurrencyPair(base: "USD", quote: "EUR")
    && ForeignGrossDraft.pair(type: "DIVIDENDS", securityCurrency: "EUR", bookingCurrency: "EUR")
      == nil,
  "FX fields display the original currency and exchange rate direction")
var foreignBuy = PortfolioCore.Transaction(
  id: "fxBuy", ownerType: "portfolio", ownerId: "depot", type: "BUY", date: "2025-03-12",
  amount: "105.00", currency: "EUR", shares: "1", securityId: "usd",
  units: [TransactionUnit(type: "FEE", amount: "5.00", currency: "EUR")])
var grossInput = ForeignGrossDraft()
grossInput.amount = "110,00"
grossInput.rate = "0,909090909091"
try grossInput.apply(to: &foreignBuy, original: nil, pair: fxPair)
try require(
  foreignBuy.units.last?.amount == "100" && foreignBuy.units.last?.forexAmount == "110"
    && foreignBuy.units.last?.exchangeRate == "0.909090909091",
  "An FX purchase saves the documented rate and gross amount before fees")
var foreignDividend = PortfolioCore.Transaction(
  id: "fxDiv", ownerType: "account", ownerId: "konto", type: "DIVIDENDS", date: "2025-03-12",
  amount: "90", currency: "EUR", shares: "1", securityId: "usd",
  units: [TransactionUnit(type: "TAX", amount: "10", currency: "EUR")])
try grossInput.apply(to: &foreignDividend, original: nil, pair: fxPair)
try require(
  foreignDividend.units.last?.amount == "100" && foreignDividend.units.last?.forexAmount == "110",
  "An FX dividend saves the gross amount including tax")
var foreignSale = foreignBuy
foreignSale.type = "SELL"
foreignSale.amount = "95"
try grossInput.apply(to: &foreignSale, original: nil, pair: fxPair)
try require(
  foreignSale.units.last?.amount == "100", "FX-Verkauf berücksichtigt Kosten vor Gutschrift")
var preserved = foreignBuy
preserved.units.reverse()
preserved.units[0].exchangeRate = "0.909090909090909090"
var noteEdit = preserved
noteEdit.note = "Geänderte Notiz"
noteEdit.units = try editedTransactionCharges(
  noteEdit.units, fee: "5,00", tax: "", currency: "EUR")
try ForeignGrossDraft(original: preserved, pair: fxPair)
  .apply(to: &noteEdit, original: preserved, pair: fxPair)
try require(noteEdit.units == preserved.units, "Editing the note preserves the original units exactly")
var inconsistent = preserved
inconsistent.amount = "125"
let invalidGross: Void? = try? ForeignGrossDraft(original: preserved, pair: fxPair)
  .apply(to: &inconsistent, original: preserved, pair: fxPair)
try require(invalidGross == nil, "Inconsistent edits to FX amounts are rejected")
var missingGross = foreignBuy
missingGross.units.removeAll { $0.type == "GROSS_VALUE" }
let missingFXFields: Void? = try? ForeignGrossDraft().apply(
  to: &missingGross, original: nil, pair: fxPair)
try require(missingFXFields == nil, "New FX transactions require explicit document values")

let matrixWithGap = PaymentMatrix(
  [
    PaymentSample(vehicleId: "old", date: "2024-12-31", amount: "999", transactionId: "excluded"),
    PaymentSample(vehicleId: "a", date: "2025-01-02", amount: "10", transactionId: "first"),
    PaymentSample(vehicleId: "b", date: "2025-02-01", amount: nil, transactionId: "gap"),
    PaymentSample(vehicleId: "c", date: "2025-03-15", amount: "-2.05", transactionId: "charge"),
  ], from: "2024-12-31", to: "2025-03-16", grouping: .month,
  names: ["a": "Aktiv", "b": "Früher B", "c": "Früher C"], retired: ["b", "c"])
try require(
  matrixWithGap.periods.map(\.id) == ["2025-01-01", "2025-02-01", "2025-03-01"]
    && matrixWithGap.rows.count == 2
    && matrixWithGap.totals["2025-01-01"] == .known(10)
    && matrixWithGap.totals["2025-02-01"] == .unknown
    && matrixWithGap.total == .unknown,
  "The payment matrix groups the reporting period and preserves missing amounts")
try require(
  matrixWithGap.transactionIds == ["first", "gap", "charge"]
    && matrixWithGap.csv("EUR").contains("\"Inaktive Anlagen\";0;Unbekannt;-2.05;Unbekannt"),
  "Payment matrix CSV and transaction references")

let savedRates = [
  ExchangeRate(date: "2024-11-02", baseCurrency: "EUR", currency: "USD", rate: "1.005000000"),
  ExchangeRate(date: "2025-05-09", baseCurrency: "EUR", currency: "USD", rate: "1.1234567890"),
  ExchangeRate(date: "2025-05-09", baseCurrency: "EUR", currency: "CHF", rate: "0.90"),
  ExchangeRate(date: "2025-05-09", baseCurrency: "EUR", currency: "ZED", rate: "0"),
  ExchangeRate(date: "2025-02-31", baseCurrency: "EUR", currency: "CHF", rate: "0.8"),
]
let currencies = CurrencyRateSeries.index(savedRates.reversed())
let preferred = CurrencyRateSeries.preferred(in: currencies, base: "EUR")
try require(
  currencies.map(\.id.quote) == ["CHF", "USD"] && preferred?.quote == "USD",
  "The currency overview includes valid stored pairs")
let dollar = currencies[1]
try require(
  dollar.rows(in: .quarter).map(\.id) == ["2025-05-09"]
    && dollar.rows(in: .year).map(\.id) == ["2024-11-02", "2025-05-09"]
    && currencies[0].observations.count == 1,
  "Historical quote filters use the latest quote and valid dates")
let currencyCSV = dollar.csv(dollar.rows(in: .quarter))
try require(
  currencyCSV
    == "\u{feff}Datum;Basiswährung;Kurswährung;Wechselkurs\r\n2025-05-09;EUR;USD;\"1.1234567890\"",
  "Quote CSV preserves the stored decimal text")
let denseRates = (0..<950).map { offset in
  CurrencyRateObservation(
    id: String(format: "%04d", offset), rate: "1",
    value: offset == 123 ? 5 : offset == 734 ? 0.2 : 1)
}
let chartRates = CurrencyRateSeries.chartSamples(denseRates)
try require(
  chartRates.first?.id == "0000" && chartRates.last?.id == "0949"
    && chartRates.map(\.id) == chartRates.map(\.id).sorted()
    && chartRates.map(\.value).max() == 5 && chartRates.map(\.value).min() == 0.2
    && chartRates.count <= 802,
  "Quote charts preserve endpoints and extremes in large series")
let converterAmount = try CurrencyConversionInput.amount("-1.234,50")
let converterPrecision = try? CurrencyConversionInput.amount("1,234")
try require(
  converterAmount == "-1234.5" && converterPrecision == nil,
  "The currency converter parses German amounts to cent precision")
let converter = try PortfolioFX(PortfolioDocument(exchangeRates: Array(savedRates.prefix(3))))
let converterMoney = try converter.convert("1", from: "EUR", to: "USD", date: "2024-11-03")
let unavailableCurrency = try converter.convert("1", from: "EUR", to: "CHF", date: "2024-11-03")
try require(
  converterMoney == "1" && unavailableCurrency == nil,
  "Historical conversion uses the last rate and Portfolio Performance rounding")

try require(
  DashboardInterval.parse("B", relativeTo: referenceDate)
    == DashboardInterval(start: "2025-01-31", end: "2025-02-28"), "Voriger Monat")
try require(
  DashboardInterval.parse("C", relativeTo: referenceDate)
    == DashboardInterval(start: "2024-09-30", end: "2024-12-31"), "Voriges Quartal")
try require(
  DashboardInterval.parse("X", relativeTo: referenceDate)
    == DashboardInterval(start: "2024-12-31", end: "2025-03-12"), "Laufendes Jahr")
try require(
  DashboardInterval.parse("T3", relativeTo: referenceDate)
    == DashboardInterval(start: "2025-03-07", end: "2025-03-12"), "Trading days across a weekend")
try require(
  DashboardInterval.parse("F2025-02-30_2025-03-12", relativeTo: referenceDate) == nil,
  "An invalid date is rejected")
try require(
  DashboardInterval(start: "2025-02-13", end: "2025-03-12").completeMonths()
    == DashboardInterval(start: "2025-01-31", end: "2025-03-31"), "Monatshitze deckt Randmonate ab")

var report = DashboardReportCache(document: document, costMethod: "fifo")
let total = report.evaluate(DashboardWidget(type: "TOTAL_SUM"), kind: .totalSum, interval: interval)
try require(approximate(value(total), 1_000), "Total assets")
let savings = report.evaluate(DashboardWidget(type: "SAVINGS"), kind: .savings, interval: interval)
try require(approximate(value(savings), 1_000), "Net deposits")
let depot = report.evaluate(
  DashboardWidget(type: "TOTAL_SUM", configuration: ["DATA_SERIES": "Portfoliop"]), kind: .totalSum,
  interval: interval)
try require(approximate(value(depot), 0), "Brokerage holdings without the account balance")
let withAccount = report.evaluate(
  DashboardWidget(type: "TOTAL_SUM", configuration: ["DATA_SERIES": "[+]Portfoliop"]),
  kind: .totalSum, interval: interval)
try require(approximate(value(withAccount), 1_000), "Brokerage holdings with the settlement account")
let ratio = report.evaluate(
  DashboardWidget(type: "RATIO", configuration: ["SECONDARY_DATA_SERIES": "Accounta"]),
  kind: .ratio, interval: interval)
try require(approximate(value(ratio), 100), "Valuation ratio")
let exchange = report.evaluate(
  DashboardWidget(type: "EXCHANGE_RATE"), kind: .exchangeRate, interval: interval)
try require(approximate(value(exchange), 1.2), "Exchange rate display")

let custom = report.evaluate(
  DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": "custom"]), kind: .returnChart,
  interval: interval)
if case .chart(let chart, isReturn: true) = custom.report {
  try require(
    chart.series.map(\.id) == ["Client-totals", "[b]Securityb"],
    "Referenced PP chart configuration")
  try require(approximate(chart.series.last?.points.last?.value, 20), "Benchmark chart")
} else {
  throw CheckFailure(description: "The performance chart is missing")
}
let chart = report.evaluate(
  DashboardWidget(type: "ASSET_CHART"), kind: .assetChart, interval: interval)
if case .chart(let chart, isReturn: false) = chart.report {
  try require(
    chart.series.last?.points.map(\.value) == [0, 1000, 0], "Tageszufluss im Vermögensdiagramm")
} else {
  throw CheckFailure(description: "The asset chart is missing")
}

let importedChartCatalog = DashboardChartCatalog(chartSettings.chartProfiles)
try require(
  importedChartCatalog.profiles(isReturn: true).map(\.id) == ["default", "custom"]
    && importedChartCatalog.profiles(isReturn: false).map(\.id) == ["asset-default", "asset-custom"],
  "Each widget type lists chart profiles in their original order")
let assetOnlyWidget = DashboardWidget(
  type: "ASSET_CHART", configuration: ["CONFIG_UUID": "asset-custom"])
let selectedAssetProfile = report.evaluate(assetOnlyWidget, kind: .assetChart, interval: interval)
let mismatchedProfile = report.evaluate(
  DashboardWidget(type: "ASSET_CHART", configuration: ["CONFIG_UUID": "custom"]),
  kind: .assetChart, interval: interval)
if case .chart(let selected, isReturn: false) = selectedAssetProfile.report,
  case .chart(let fallback, isReturn: false) = mismatchedProfile.report
{
  try require(
    selected.series.map(\.id) == ["Client-totals"]
      && fallback.series.map(\.id) == ["Client-totals", "Client-transferals"]
      && fallback.warnings.contains { $0.contains("nicht gefunden") },
    "An explicit profile is selected and an unknown UUID uses the first matching original profile")
} else {
  throw CheckFailure(description: "The chart profile was not calculated")
}
var chartSelectionDocument = try parsePortfolioXML(
  raw.replacingOccurrences(
    of: "<client>", with: "<client><version>70</version><baseCurrency>EUR</baseCurrency>"))
chartSelectionDocument.dashboards = [
  Dashboard(
    id: "10000000-0000-4000-8000-000000000001", name: "Profile",
    columns: [DashboardColumn(widgets: [assetOnlyWidget])])
]
let savedChartSelection = try exportPortfolioXML(chartSelectionDocument)
let reparsedChartSelection = try parsePortfolioXML(savedChartSelection)
let savedProfiles = DashboardChartCatalog(reparsedChartSelection.chartProfiles)
try require(
  reparsedChartSelection.dashboards[0].columns[0].widgets[0].configuration["CONFIG_UUID"]
    == "asset-custom"
    && savedProfiles.profiles(isReturn: true) == importedChartCatalog.profiles(isReturn: true)
    && savedProfiles.profiles(isReturn: false) == importedChartCatalog.profiles(isReturn: false)
    && savedChartSelection.contains("#994422;DASH;false;2;true;#994422"),
  "Changing the widget profile saves its reference and preserves the original chart data in XML")













let csv = parsePriceCSV("Datum;Kurs\r\n2025-01-01;100,12345678\r\n2025-01-03;121,25\r\n")
try require(csv.errors.isEmpty && csv.prices.count == 2, "Read the quote file")
var edited = security
edited.latest = Price(date: "2025-01-03", value: "119")
edited.latestDetails = LatestQuoteDetails(high: "121", low: "117.01", volume: "0")
applyPriceCSV(csv.prices, to: &edited)
try require(
  edited.latest?.value == "119"
    && edited.latestDetails?.volume == "0"
    && edited.prices.map(\.value) == ["100.12345678", "121.25"],
  "Price history CSV preserves the separate latest quote on the same date")
try require(
  parsePriceCSV(exportPriceCSV(edited.prices)).prices == edited.prices,
  "Price history CSV round-trips without loss")
try require(
  WorkbenchFormat.quote("0.12345678", "EUR") == "0,12345678 EUR",
  "The quote view shows eight decimal places")
let historicalOne = edited.prices[0]
let historicalTwo = edited.prices[1]
let originalLatest = edited.latest
var latestEdit = edited
try applyManualPrice(
  Price(date: historicalTwo.date, value: "119.87654321"), original: originalLatest,
  target: .latest, originalDetails: edited.latestDetails, to: &latestEdit)
try require(
  latestEdit.latest?.value == "119.87654321" && latestEdit.prices == edited.prices
    && latestEdit.latestDetails == edited.latestDetails,
  "Edit the latest quote separately on the same date")
try applyManualPrice(
  nil, original: latestEdit.latest, target: .latest,
  originalDetails: latestEdit.latestDetails, to: &latestEdit)
try require(
  latestEdit.latest == nil && latestEdit.latestDetails == nil && latestEdit.prices == edited.prices,
  "Deleting the latest quote retains all historical quotes")
var historyEdit = edited
try applyManualPrice(nil, original: historicalTwo, target: .history, to: &historyEdit)
try require(
  historyEdit.latest == originalLatest && historyEdit.prices == [historicalOne],
  "Deleting a historical quote retains the separate latest quote on the same date")
let replacement = Price(date: historicalTwo.date, value: "118")
var conflicting = edited
let unconfirmedCreation: Void? = try? applyManualPrice(
  replacement, original: nil, target: .history, to: &conflicting)
let unconfirmedMove: Void? = try? applyManualPrice(
  replacement, original: historicalOne, target: .history, to: &conflicting)
try require(
  unconfirmedCreation == nil && unconfirmedMove == nil && conflicting == edited,
  "A duplicate quote date requires confirmation when creating or moving a quote")
try applyManualPrice(
  replacement, original: historicalOne, target: .history, replacing: historicalTwo,
  to: &conflicting)
try require(
  conflicting.prices == [replacement] && conflicting.latest == originalLatest,
  "A confirmed replacement changes historical quotes only")
let outdatedConfirmation: Void? = try? applyManualPrice(
  Price(date: historicalTwo.date, value: "117"), original: nil, target: .history,
  replacing: historicalTwo, to: &conflicting)
let outdatedLatest: Void? = try? applyManualPrice(
  nil, original: Price(date: historicalTwo.date, value: "1"), target: .latest, to: &conflicting)
let outdatedDetails: Void? = try? applyManualPrice(
  nil, original: originalLatest, target: .latest,
  originalDetails: LatestQuoteDetails(high: "120"), to: &conflicting)
try require(
  outdatedConfirmation == nil && outdatedLatest == nil && outdatedDetails == nil
    && conflicting.prices == [replacement] && conflicting.latest == originalLatest
    && conflicting.latestDetails == edited.latestDetails,
  "Intervening quote updates are preserved")
let historicFeed = Security(
  id: "feed", name: "Kurswert", currency: "EUR", ticker: "BASE", feed: "YAHOO",
  feedProperties: ["GENERIC-JSON-CLOSE": "$.historic", "ORIGINAL-FIELD": "behalten"])
var separateFeed = historicFeed
var latestDraft = LatestQuoteDraft(historicFeed)
latestDraft.feed = "GENERIC-JSON"
latestDraft.ticker = " ALT "
latestDraft.url = "https://example.test/quote"
latestDraft.json = ["DATE": "$.day", "CLOSE": "$.close", "HIGH": "$.high", "FACTOR": "0,5"]
try latestDraft.apply(to: &separateFeed, original: historicFeed)
try require(
  separateFeed.latestFeed == "GENERIC-JSON" && separateFeed.latestFeedURL == latestDraft.url
    && separateFeed.feed == "YAHOO" && separateFeed.ticker == "BASE"
    && separateFeed.feedProperties?["GENERIC-JSON-CLOSE"] == "$.historic"
    && separateFeed.feedProperties?["GENERIC-JSON-HIGH-LATEST"] == "$.high"
    && separateFeed.feedProperties?["GENERIC-JSON-FACTOR-LATEST"] == "0.5"
    && separateFeed.feedProperties?["TICKER-SYMBOL-LATEST"] == "ALT",
  "The separate latest quote saves its own PP fields and preserves the history configuration")
var importedJSON = Security(
  id: "imported-json", name: "Importierte JSON-Quelle", currency: "EUR",
  feed: "GENERIC-JSON", latestFeed: "GENERIC-JSON",
  feedProperties: [
    "GENERIC-JSON-DATE": "$.historicalDate", "GENERIC-JSON-CLOSE": "$.historicalClose",
    "GENERIC-JSON-FACTOR": "1e-3", "GENERIC-JSON-DATE-LATEST": "$.latestDate",
    "GENERIC-JSON-CLOSE-LATEST": "$.latestClose", "GENERIC-JSON-FACTOR-LATEST": "1e-3",
    "ORIGINAL-FIELD": "behalten",
  ])
let beforeJSON = importedJSON
var historicalJSON = beforeJSON.feedProperties ?? [:]
historicalJSON["GENERIC-JSON-CLOSE"] = "$.historicalNew"
try HistoricalJSONQuoteDraft.apply(historicalJSON, to: &importedJSON, original: beforeJSON)
var editedLatestJSON = LatestQuoteDraft(beforeJSON)
editedLatestJSON.json["CLOSE"] = "$.latestNew"
try editedLatestJSON.apply(to: &importedJSON, original: beforeJSON)
try require(
  importedJSON.feedProperties?["GENERIC-JSON-CLOSE"] == "$.historicalNew"
    && importedJSON.feedProperties?["GENERIC-JSON-CLOSE-LATEST"] == "$.latestNew"
    && importedJSON.feedProperties?["GENERIC-JSON-FACTOR"] == "1e-3"
    && importedJSON.feedProperties?["GENERIC-JSON-FACTOR-LATEST"] == "1e-3"
    && importedJSON.feedProperties?["ORIGINAL-FIELD"] == "behalten",
  "Path changes preserve the original exponent factors for historical and latest quotes")
historicalJSON["GENERIC-JSON-FACTOR"] = "0,125"
editedLatestJSON.json["FACTOR"] = ""
try HistoricalJSONQuoteDraft.apply(historicalJSON, to: &importedJSON, original: beforeJSON)
try editedLatestJSON.apply(to: &importedJSON, original: beforeJSON)
try require(
  importedJSON.feedProperties?["GENERIC-JSON-FACTOR"] == "0.125"
    && importedJSON.feedProperties?["GENERIC-JSON-FACTOR-LATEST"] == nil,
  "Changed factors are validated and cleared factors are removed")
var inheritedFeed = separateFeed
var inheritedDraft = LatestQuoteDraft(separateFeed)
inheritedDraft.feed = ""
try inheritedDraft.apply(to: &inheritedFeed, original: separateFeed)
try require(
  inheritedFeed.latestFeed == nil && inheritedDraft.effectiveFeed(historical: "YAHOO") == "YAHOO"
    && inheritedFeed.feedProperties?["ORIGINAL-FIELD"] == "behalten",
  "Applying the historical quote source preserves additional metadata")
var invalidFeed = historicFeed
latestDraft.url = "http://example.test/quote"
let invalidLatest: Void? = try? latestDraft.apply(to: &invalidFeed, original: historicFeed)
try require(
  invalidLatest == nil && invalidFeed == historicFeed,
  "An invalid separate quote source preserves the security details")
var navDraft = LatestQuoteDraft(historicFeed)
navDraft.feed = "CREDITSUISSE_HTML_TABLE"
navDraft.url = "https://example.test/nav"
var navFeed = historicFeed
try navDraft.apply(to: &navFeed, original: historicFeed)
try require(
  navFeed.latestFeedURL == navDraft.url && navFeed.latestFeed == navDraft.feed
    && navFeed.feed == historicFeed.feed && navFeed.feedProperties == historicFeed.feedProperties,
  "Credit-Suisse-NAV übernimmt eine separate HTTPS-Quelle und erhält die historischen Einstellungen"
)
var datasetDraft = QuandlQuoteDraft(historicFeed)
datasetDraft.code = "  TEST/FUNDS-01  "
datasetDraft.close = " Net Asset Value "
var datasetSecurity = historicFeed
datasetSecurity.latestFeed = QuandlQuoteDraft.feed
try datasetDraft.apply(to: &datasetSecurity, original: historicFeed)
try require(
  datasetSecurity.feedProperties?["QUANDLCODE"] == "TEST/FUNDS-01"
    && datasetSecurity.feedProperties?["QUANDLCLOSE"] == "Net Asset Value"
    && datasetSecurity.feed == historicFeed.feed
    && datasetSecurity.feedProperties?["ORIGINAL-FIELD"] == "behalten",
  "Quandl-Parameter sind auch für eine getrennte letzte Kursquelle verfügbar und erhalten fremde Felder"
)
var changedDataset = datasetSecurity
var datasetEdit = QuandlQuoteDraft(datasetSecurity)
datasetEdit.close = " "
try datasetEdit.apply(to: &changedDataset, original: datasetSecurity)
datasetEdit.code = "../../unzulässig"
let invalidDataset: Void? = try? datasetEdit.apply(to: &changedDataset, original: datasetSecurity)
try require(
  changedDataset.feedProperties?["QUANDLCLOSE"] == nil
    && changedDataset.feedProperties?["QUANDLCODE"] == "TEST/FUNDS-01" && invalidDataset == nil,
  "The optional Quandl column can be cleared and invalid input preserves the record")
let bookingCSV = exportCSV(document)
let importedBookings = parseCSV(
  bookingCSV, context: ImportContext(accountId: account.id, baseCurrency: "EUR"))
try require(
  importedBookings.errors.isEmpty && importedBookings.transactions.first?.amount == "1000",
  "Transaction CSV export can be read for a target account")

var classified = document
classified.securities[0].events = [
  SecurityEvent(
    date: "2025-01-03", type: "DIVIDEND_PAYMENT", paymentDate: "2025-01-03", amount: "2.50",
    currency: "EUR"),
  SecurityEvent(
    date: "2025-01-04", type: "DIVIDEND_PAYMENT", paymentDate: "2025-01-08", amount: "1",
    currency: "EUR"),
]
classified.securityAttributeDefinitions = [
  SecurityAttributeDefinition(
    id: "limit", name: "Obere Schwelle", kind: "limit",
    target: "name.abuchen.portfolio.model.Security"),
  SecurityAttributeDefinition(
    id: "date", name: "Wiedervorlage", kind: "date", target: "name.abuchen.portfolio.model.Security"
  ),
]
classified.securities[0].typedAttributes = [
  "limit": SecurityAttributeValue(
    kind: "limit", limit: "120", relationalOperator: "GREATER_OR_EQUAL"),
  "date": SecurityAttributeValue(kind: "date", date: "2025-01-03"),
]
classified.taxonomies = [
  Taxonomy(
    id: "taxonomy", name: "Anlageklassen",
    root: Classification(
      id: "root", name: "Gesamt",
      children: [
        Classification(
          id: "share", name: "Aktien",
          assignments: [ClassificationAssignment(vehicleId: "b", weight: "6000")])
      ]))
]
classified.transactions += [
  Transaction(
    id: "d", ownerType: "account", ownerId: "a", type: "DIVIDENDS", date: "2025-01-03",
    amount: "100", currency: "EUR", shares: "0", securityId: "b"),
  Transaction(
    id: "b1", ownerType: "portfolio", ownerId: "p", type: "DELIVERY_INBOUND", date: "2025-01-02",
    amount: "100", currency: "EUR", shares: "1", securityId: "b",
    units: [TransactionUnit(type: "FEE", amount: "5", currency: "EUR")]),
]
var advanced = DashboardReportCache(document: classified, costMethod: "fifo")
let limits = advanced.evaluate(
  DashboardWidget(type: "LIMIT_EXCEEDED", configuration: ["ATTRIBUTE_UUID": "limit"]),
  kind: .limitExceeded, interval: interval)
if case .rows(let rows) = limits.report {
  try require(
    rows.count == 1 && approximate(rows[0].value.value, 120), "Erreichtes inklusives Kurslimit")
} else {
  throw CheckFailure(description: "Price limit report is missing")
}
let reminders = advanced.evaluate(
  DashboardWidget(type: "FOLLOW_UP", configuration: ["REPORTING_PERIOD": "FUTURE"]),
  kind: .followUp, interval: interval)
if case .rows(let rows) = reminders.report {
  try require(
    rows.count == 1 && rows[0].title.contains("Wiedervorlage"),
    "Review reminders include the cutoff date")
} else {
  throw CheckFailure(description: "Review reminder report is missing")
}
let dividendEvents = advanced.evaluate(
  DashboardWidget(type: "DIVIDEND_EVENT_LIST"), kind: .dividendEvents, interval: interval)
if case .rows(let rows) = dividendEvents.report {
  try require(
    rows.count == 3 && rows[0].value.detail == "Ex- und Zahlungstag",
    "Show a dividend event with the same date only once")
} else {
  throw CheckFailure(description: "Dividend event report is missing")
}
let grouped = advanced.evaluate(
  DashboardWidget(type: "EARNINGS_BY_TAXONOMY"), kind: .earningsByTaxonomy, interval: interval)
if case .pie(let slices, _) = grouped.report {
  try require(slices.map(\.value) == [60, 40], "Income is allocated by weight, with the remainder unassigned")
} else {
  throw CheckFailure(description: "Classified income is missing")
}
let investments = advanced.evaluate(
  DashboardWidget(type: "HEATMAP_INVESTMENTS", configuration: ["NET_GROSS": "GROSS"]),
  kind: .investmentsHeatmap, interval: interval)
if case .investmentHeatmap(let years, let currency, let showsAverage) = investments.report {
  try require(
    years.first?.months.first == 9500 && currency == "EUR" && !showsAverage,
    "Gross investment deducts purchase fees")
} else {
  throw CheckFailure(description: "Investment overview is missing")
}
try require(
  approximate(fireYears(current: 0, target: 120_000, savings: 1_000, annualReturn: 0), 10),
  "FIRE model without investment returns")
try require(
  dashboardCent(Decimal(string: "1.235")!) == Decimal(string: "1.23"),
  "Half-down rounding to the nearest cent")
try require(
  dashboardCent(Decimal(string: "-1.235")!) == Decimal(string: "-1.23"),
  "Half-down rounding for negative amounts")

let monthlyCompounded = DashboardChartAggregation.monthly.aggregate(
  [("2025-01-02", 10), ("2025-01-03", 10), ("2025-02-01", 3)], compounding: true)
try require(
  monthlyCompounded.map(\.0) == ["2025-01-03", "2025-02-01"]
    && approximate(monthlyCompounded.first?.1, 21), "Monthly returns compound")
let finalObservations = DashboardChartAggregation.quarterly.aggregate(
  [("2025-01-02", 3), ("2025-03-31", 17), ("2025-04-05", 20)], compounding: false)
try require(finalObservations.map(\.1) == [17, 20], "Kumulierte Rendite je Quartalsende")
var original = classified.securities[0]
original.typedAttributes?["other"] = SecurityAttributeValue(kind: "other", sourcePath: "/opaque")
var draft = SecurityAttributeDraft(
  definitions: classified.securityAttributeDefinitions ?? [], values: original.typedAttributes)
draft.update("limit") {
  $0.limit = "126,25"
  $0.operation = .smaller
}
let newDate = try draft.addDefinition(name: "Rückfrage", kind: "date")
draft.update(newDate) { $0.date = WorkbenchFormat.day("2025-04-15")! }
var definitions = classified.securityAttributeDefinitions
original.prices.append(Price(date: "2025-01-04", value: "130"))
try draft.apply(to: &original, definitions: &definitions)
try require(
  original.typedAttributes?["limit"]?.limit == "126.25"
    && original.typedAttributes?["limit"]?.relationalOperator == "SMALLER",
  "Edit a price limit with the German decimal separator")
try require(
  original.typedAttributes?[newDate]?.date == "2025-04-15"
    && definitions?.contains(where: { $0.id == newDate && $0.kind == "date" }) == true,
  "Save the review reminder and its definition together")
try require(
  original.typedAttributes?["other"]?.sourcePath == "/opaque"
    && original.prices.last?.value == "130",
  "Preserve unknown attributes and concurrently downloaded prices")
draft.update("limit") { $0.enabled = false }
definitions = classified.securityAttributeDefinitions
try draft.apply(to: &original, definitions: &definitions)
try require(
  original.typedAttributes?["limit"] == nil && original.typedAttributes?[newDate] != nil,
  "Remove only the deselected attribute")

var mismatched = classified
let dividendIndex = mismatched.transactions.firstIndex { $0.id == "d" }!
mismatched.transactions[dividendIndex].units = [
  TransactionUnit(type: "FEE", amount: "2", currency: "USD")
]
var grossReport = DashboardReportCache(document: mismatched, costMethod: "fifo")
let unknownGross = grossReport.evaluate(
  DashboardWidget(type: "EARNINGS", configuration: ["NET_GROSS": "GROSS"]), kind: .earnings,
  interval: interval)
if case .earnings(_, _, let total, _, _) = unknownGross.report {
  try require(
    total == nil && !unknownGross.warnings.isEmpty,
    "Gross value remains unavailable when the fee currency cannot be resolved")
} else {
  throw CheckFailure(description: "Gross report is missing")
}
let validNet = grossReport.evaluate(
  DashboardWidget(type: "EARNINGS"), kind: .earnings, interval: interval)
if case .earnings(_, _, let total, _, _) = validNet.report {
  try require(
    approximate(total, 100), "Net income remains available when a fee unit uses a foreign currency")
} else {
  throw CheckFailure(description: "Net report is missing")
}

let syntheticURL = ReferenceCase.resolve("reference/synthetic.xml")
if FileManager.default.fileExists(atPath: syntheticURL.path) {
  let synthetic = try parsePortfolioXML(String(contentsOf: syntheticURL, encoding: .utf8))
  var comparator = DashboardReportCache(document: synthetic, costMethod: "fifo")
  let contributorInterval = DashboardInterval(start: "2024-12-31", end: "2025-06-30")
  let top = comparator.evaluate(
    DashboardWidget(
      type: "PERFORMANCE_TOP_CONTRIBUTORS", configuration: ["LAYOUT": "ONLY_SECURITIES"]),
    kind: .topContributors, interval: contributorInterval)
  if case .rows(let rows) = top.report {
    try require(
      rows.count == 2 && approximate(rows[0].value.value, 188.44)
        && approximate(rows[1].value.value, 50), "Value contributions match the PP 0.90 reference")
  } else {
    throw CheckFailure(description: "Value contribution report is missing")
  }
  let extended = comparator.evaluate(
    DashboardWidget(type: "PERFORMANCE_TOP_CONTRIBUTORS"),
    kind: .topContributors, interval: contributorInterval)
  if case .unavailable(let message) = extended.report {
    try require(
      message.contains("Beiträgen je Währung"), "Unsupported layout explains the limitation")
  } else {
    throw CheckFailure(description: "Unsupported layout appears complete")
  }

  let reportOptions = OverviewOptions(date: "2025-06-30", from: "2024-12-31")
  let fees = try calculatePayments(synthetic, options: reportOptions, mode: .fees, gross: false)
  let feeMatrix = PaymentMatrix(
    fees.entries.map {
      PaymentSample(
        vehicleId: $0.vehicleId, date: $0.date, amount: $0.amount, transactionId: $0.transactionId)
    }, from: "2024-12-31", to: "2025-06-30", grouping: .quarter, names: ledgerNames(synthetic))
  try require(
    feeMatrix.totals["2025-01-01"]?.csv == "-5"
      && feeMatrix.totals["2025-04-01"]?.csv == "-1.23" && feeMatrix.total.csv == "-6.23",
    "Quarterly payment costs match Portfolio Performance")
  let syntheticOverview = try calculateOverview(synthetic, options: reportOptions)
  let riskSeries = RiskReturnSeries.portfolio(
    syntheticOverview, name: "Gesamtportfolio", risk: calculateRisk(syntheticOverview.timeline))
  let twrPoint = riskSeries.point(returns: .twr, measure: .volatility)
  let irrPoint = riskSeries.point(returns: .irr, measure: .downside)
  try require(
    approximate(twrPoint?.performance, 12.227500000000036)
      && approximate(twrPoint?.volatility, 8.775182278106372),
    "Risk and return point matches PP 0.90 for TWR and volatility")
  try require(
    approximate(irrPoint?.performance, 26.35435760737739)
      && approximate(irrPoint?.volatility, 0.8255229331283658),
    "Risk and return point matches PP 0.90 for IRR and semi-volatility")
  let comparison = loadRiskReturnComparisons(
    synthetic, options: reportOptions, includeSecurities: true,
    benchmarkId: synthetic.securities.first?.id)
  let benchmarkPoint = comparison.series.first { $0.kind == .benchmark }?
    .point(returns: .irr, measure: .volatility)
  try require(
    comparison.series.map(\.kind) == [.security, .benchmark]
      && approximate(benchmarkPoint?.performance, 57.54048693902616)
      && approximate(benchmarkPoint?.volatility, 22.414305164729326),
    "Security and PP benchmark use separate coordinates")

  let trades = try collectClosedTrades(synthetic, options: reportOptions)
  let tradeRows = TradeReportRow.rows(trades)
  let tradeNames = ledgerNames(synthetic)
  let open = tradeRows.filter { $0.matches(.open, .all, search: "", names: tradeNames) }
  let closed = tradeRows.filter { $0.matches(.closed, .profit, search: "", names: tradeNames) }
  try require(
    open.count == 1 && open.first?.currentOrExit == "938.44" && open.first?.shares == "7.5",
    "Open trades include market value and share quantity")
  try require(
    closed.count == 1 && closed.first?.end != nil
      && tradeRows.filter { $0.matches(.closed, .loss, search: "", names: tradeNames) }.isEmpty,
    "Closed trades can be filtered by profit or loss")
  let originalBookings = closed.first?.originalTransactions(in: synthetic) ?? []
  try require(
    originalBookings.map(\.id) == [
      "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1",
      "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2",
    ] && WorkbenchFormat.decimal(originalBookings.first?.shares) == 10,
    "The closed trade lists its original buy and sell in order, with the full buy quantity")
  try require(
    tradeRows.filter { $0.matches(.all, .all, search: "unbekannt", names: tradeNames) }.isEmpty,
    "Trade search filters by security and portfolio names")
}

let groupURL = ReferenceCase(id: "scopes/multi-group").file("input/multi-group")
if FileManager.default.fileExists(atPath: groupURL.path) {
  let groupDocument = try parsePortfolioXML(String(contentsOf: groupURL, encoding: .utf8))
  let exampleGroup = PortfolioGroup(
    id: "sample-group", name: "Gemeinsame Anlagen",
    portfolioIds: groupDocument.portfolios.map(\.id),
    accountIds: ["22222222-2222-4222-8222-222222222222"])
  let groupedOverview = try calculateGroupOverview(
    groupDocument, group: exampleGroup,
    options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"))
  try require(
    groupedOverview.totalValue == "2494.8" && groupedOverview.balances.count == 1
      && approximate(groupedOverview.twr, 13.165332848398958),
    "Selecting accounts and portfolios together shows PP group value and return")
}

var weightDraft = GroupWeightDraft()
weightDraft[.account("account")] = "12,34"
weightDraft[.portfolio("portfolio")] = "100,00"
weightDraft[.account("removed")] = "50"
let weightDocument = PortfolioDocument(
  accounts: [Account(id: "account", name: "Konto", currency: "EUR")],
  portfolios: [Portfolio(id: "portfolio", name: "Depot")])
var draftGroup = PortfolioGroup(id: "group", name: "Gruppe", portfolioIds: ["portfolio"], accountIds: ["account"])
var defaultGroup = draftGroup
try weightDraft.apply(to: &draftGroup, in: weightDocument)
try GroupWeightDraft().apply(to: &defaultGroup, in: weightDocument)
try require(
  draftGroup.accountWeights == ["account": 1234] && draftGroup.portfolioWeights == nil
    && defaultGroup.accountWeights == nil && defaultGroup.portfolioWeights == nil
    && GroupWeightDraft.display(1234) == "12,34\u{00a0}%"
    && GroupWeightDraft.display(nil) == "100\u{00a0}%",
  "Group weights support hundredths of a percentage point and drop deselected members")
for invalid in ["0", "100,01", "0,001", ""] {
  weightDraft[.account("account")] = invalid
  var invalidGroup = draftGroup
  let result = Result { try weightDraft.apply(to: &invalidGroup, in: weightDocument) }
  if case .failure = result {
    try require(true, "Reject invalid group weight \(invalid.debugDescription)")
  } else {
    throw CheckFailure(
      description: "Invalid group weight \(invalid.debugDescription) was accepted")
  }
}

struct WeightedGroupOracle: Decodable {
  struct Performance: Decodable {
    let startExclusive: String
    let endValue: String
    let irr: String
    let twr: String
  }
  struct Balance: Decodable {
    let currency: String
    let balance: String
  }
  struct Provenance: Decodable {
    struct Options: Decodable {
      let portfolios: String
      let accounts: String
      let weights: String
    }
    let options: Options
  }
  let date: String
  let balances: [Balance]
  let performance: Performance
  let provenance: Provenance
}

for (caseName, fixture, hasFX) in [
  ("weighted-half", "unusual-pair", false),
  ("weighted-mixed", "unusual-pair", false),
  ("weighted-transfers", "weighted-transfers", true),
] {
  let xmlURL = ReferenceCase.resolve("reference/\(fixture).xml")
  let goldenURL = ReferenceCase.resolve("reference/\(caseName).pp-0.90.0.json")
  let golden = try JSONDecoder().decode(WeightedGroupOracle.self, from: Data(contentsOf: goldenURL))
  var document = try parsePortfolioXML(String(contentsOf: xmlURL, encoding: .utf8))
  let input = golden.provenance.options
  let expectedWeights = try Dictionary(
    uniqueKeysWithValues: input.weights.split(separator: ",").map { token in
      let fields = token.split(separator: ":")
      guard fields.count == 2, let weight = Int(fields[1]) else {
        throw CheckFailure(description: "Invalid PP group weight")
      }
      return (String(fields[0]), weight)
    })
  var group = PortfolioGroup(
    id: caseName, name: caseName,
    portfolioIds: input.portfolios.split(separator: ",").map(String.init),
    accountIds: input.accounts.split(separator: ",").map(String.init), weights: expectedWeights)
  try GroupWeightDraft(group).apply(to: &group, in: document)
  if hasFX {
    // ECB reference rate at the original valuation date. The full daily FX
    // archive used for the return golden is unavailable to the headless test.
    document.exchangeRates = [
      ExchangeRate(date: golden.date, baseCurrency: "EUR", currency: "USD", rate: "1.1720")
    ]
  }
  let result = try calculateGroupOverview(
    document, group: group,
    options: OverviewOptions(
      date: golden.date, from: hasFX ? golden.date : golden.performance.startExclusive))
  let expectedBalances = golden.balances.compactMap { balance in
    WorkbenchFormat.decimal(balance.balance).map { "\(balance.currency)/\($0 / 100)" }
  }.sorted()
  let actualBalances = result.balances.compactMap { balance in
    WorkbenchFormat.decimal(balance.balance).map { "\(balance.currency)/\($0)" }
  }.sorted()
  try require(
    WorkbenchFormat.decimal(result.totalValue)
      == WorkbenchFormat.decimal(golden.performance.endValue).map { $0 / 100 }
      && actualBalances == expectedBalances
      && group.accountIds.allSatisfy { group.accountWeight($0) == expectedWeights[$0, default: 10_000] }
      && group.portfolioIds.allSatisfy { group.portfolioWeight($0) == expectedWeights[$0, default: 10_000] },
    "Weighted group value and account balances match PP (\(caseName))")
  if !hasFX, let irr = Double(golden.performance.irr), let twr = Double(golden.performance.twr) {
    try require(
      approximate(result.irr, irr * 100) && approximate(result.twr, twr * 100),
      "Weighted group returns match PP (\(caseName))")
  }
}




let commerzSources = try ["Dividende08", "SteuerbehandlungVonDividende08"].map { name in
  PDFImportInput(
    id: name, filename: name + ".pdf",
    text: try String(
      contentsOf: ReferenceCase.resolve("reference/importers/commerzbank-\(name).txt"), encoding: .utf8))
}
let commerzBatch = parsePDFBatch(
  commerzSources, context: ImportContext(accountId: "a", accountCurrency: "EUR"))
let pairedReview = PDFImportReview(commerzBatch, including: Set(commerzSources.map(\.id))) { _ in []
}
let pairedID = pairedReview.selection.preview.transactions.first?.id ?? ""
try require(
  pairedReview.count == 1
    && pairedReview.sourceFilenames(for: pairedID, files: commerzBatch.files)
      == ["Dividende08.pdf", "SteuerbehandlungVonDividende08.pdf"],
  "The merged PDF entry lists both source files in selection order")

let firstCash = Account(id: "first-cash", name: "Rücklage", currency: "EUR")
let otherCash = Account(id: "other-cash", name: "Giro", currency: "EUR")
func reportCash(_ id: String, _ account: String, _ type: String, _ date: String, _ amount: String)
  -> PortfolioCore.Transaction
{
  PortfolioCore.Transaction(
    id: id, ownerType: "account", ownerId: account, type: type, date: date,
    amount: amount, currency: "EUR", shares: "0")
}
let originalInterest = reportCash("interest", firstCash.id, "INTEREST", "2025-06-01", "10")
let reportGroup = PortfolioGroup(
  id: "retirement", name: "Altersvorsorge", portfolioIds: [], accountIds: [firstCash.id],
  weights: [firstCash.id: 5000])
let scopeDocument = PortfolioDocument(
  accounts: [firstCash, otherCash],
  transactions: [
    reportCash("deposit", firstCash.id, "DEPOSIT", "2025-05-01", "100"),
    reportCash("other", otherCash.id, "DEPOSIT", "2024-01-01", "1000"), originalInterest,
    reportCash("other-interest", otherCash.id, "INTEREST", "2025-05-02", "17"),
  ], portfolioGroups: [reportGroup])
let scopeRequest = ReportAnalysisRequest(
  document: scopeDocument, scope: .group(reportGroup.id),
  options: OverviewOptions(date: "2025-07-01"))
let groupContext = try scopeRequest.prepare()
let incomeRows = reportIncomeBookings(groupContext)
guard let weightedInterest = incomeRows.first else {
  throw CheckFailure(description: "Weighted interest transaction is missing")
}
try require(
  incomeRows.count == 1 && weightedInterest.amount == "5"
    && originalReportBooking(weightedInterest, in: scopeDocument) == originalInterest,
  "Group reports show weighted transactions and open the full original amount for editing")
let groupOptions = reportOptionsWithStart(groupContext)
try require(
  groupOptions.from == "2025-04-30" && groupOptions.date == "2025-07-01",
  "All Time starts within the selected scope and excludes unrelated transactions")
let scopePayments = try calculatePayments(
  groupContext.document, options: groupOptions, mode: .interest, gross: true)
try require(
  scopePayments.entries.map(\.amount) == ["5"]
    && scopePayments.entries.first?.transactionId == originalInterest.id,
  "Payment reports and transaction drill-down use the same weighted scope")
let resolvedReportScope = try scopeRequest.scope.resolve(in: scopeDocument)
let materialized = try materializePortfolioReport(scopeDocument, scope: resolvedReportScope)
var scopedDashboard = DashboardReportCache(
  document: materialized, costMethod: "fifo", original: scopeDocument,
  reportScope: resolvedReportScope)
let scopeInterval = DashboardInterval(start: "2025-04-30", end: "2025-07-01")
let dashboardTotal = scopedDashboard.evaluate(
  DashboardWidget(type: "TOTAL_SUM"), kind: .totalSum, interval: scopeInterval)
let excludedDashboardAccount = scopedDashboard.evaluate(
  DashboardWidget(type: "TOTAL_SUM", configuration: ["DATA_SERIES": "Account" + otherCash.id]),
  kind: .totalSum, interval: scopeInterval)
try require(
  value(dashboardTotal) == 55,
  "Dashboard total uses group weights and excludes unrelated accounts")
if case .unavailable(let reason) = excludedDashboardAccount.report {
  try require(
    reason.contains("außerhalb des Berichtsbereichs"),
    "Dashboard identifies the excluded account")
} else {
  throw CheckFailure(description: "Dashboard showed an account outside the report scope")
}
let otherSecurity = Security(
  id: "other-security", name: "Zweiter Titel", currency: "EUR", retired: true)
let hiddenSecurity = Security(id: "hidden", name: "Ausgeblendet", currency: "EUR")
var selectionDocument = lookupDocument
selectionDocument.securities += [otherSecurity, hiddenSecurity]
selectionDocument.watchlists = [
  Watchlist(id: "research", name: "Analyse", securityIds: [hiddenSecurity.id])
]
let visibleSelection = selectedSecurities(
  [searchSecurity.id, otherSecurity.id, hiddenSecurity.id],
  visible: [searchSecurity, otherSecurity])
let selectedSecurityIds = Set(visibleSelection.map(\.id))
try require(
  selectedSecurityIds == [searchSecurity.id, otherSecurity.id],
  "Bulk actions apply only to visible selected securities")
let retiredCount = try changeSecurityStatus(
  selectedSecurityIds, retired: true, in: &selectionDocument)
try require(
  retiredCount == 1 && selectionDocument.securities.map(\.retired) == [true, true, nil]
    && selectionDocument.transactions == lookupDocument.transactions,
  "Bulk status changes only selected records with a different status and preserves transactions")
let addedCount = try changeWatchlistMembership(
  selectedSecurityIds, watchlistId: "research", adding: true, in: &selectionDocument)
let repeatedCount = try changeWatchlistMembership(
  selectedSecurityIds, watchlistId: "research", adding: true, in: &selectionDocument)
try require(
  addedCount == 2 && repeatedCount == 0
    && selectionDocument.watchlists[0].securityIds == [
      hiddenSecurity.id, searchSecurity.id, otherSecurity.id,
    ],
  "Watchlist adds each selected security once in a stable order")
let removedCount = try changeWatchlistMembership(
  selectedSecurityIds, watchlistId: "research", adding: false, in: &selectionDocument)
try require(
  removedCount == 2 && selectionDocument.watchlists[0].securityIds == [hiddenSecurity.id]
    && selectionDocument.securities.count == 3,
  "Bulk watchlist removal preserves securities and membership in other watchlists")
let staleSelection = Result {
  try changeSecurityStatus(["missing", searchSecurity.id], retired: false, in: &selectionDocument)
}
if case .failure = staleSelection {
  try require(
    selectionDocument.securities.first?.retired == true, "A stale selection leaves every selected record unchanged"
  )
} else {
  throw CheckFailure(description: "Stale bulk selection was accepted")
}
let directBuy = BookingDefaults(
  lookupDocument,
  context: securityBookingContext(
    searchSecurity, type: "BUY", scope: .portfolio(secondPortfolio.id), document: lookupDocument))
let directDividend = BookingDefaults(
  lookupDocument,
  context: securityBookingContext(
    searchSecurity, type: "DIVIDENDS", scope: .portfolio(secondPortfolio.id),
    document: lookupDocument))
try require(
  directBuy.securityId == searchSecurity.id && directBuy.ownerId == secondPortfolio.id
    && directBuy.peerAccountId == dollarAccount.id && directBuy.type == "BUY"
    && directDividend.securityId == searchSecurity.id && directDividend.ownerType == "account"
    && directDividend.ownerId == dollarAccount.id && directDividend.type == "DIVIDENDS",
  "Direct booking uses the selected security, portfolio or settlement account, and transaction type")
let historicDelivery = PortfolioCore.Transaction(
  id: "delivery", ownerType: "portfolio", ownerId: firstPortfolio.id, type: "DELIVERY_INBOUND",
  date: "2025-01-03", amount: "150", currency: "USD", shares: "3", securityId: searchSecurity.id)
var securityLedgerDocument = lookupDocument
securityLedgerDocument.transactions.append(historicDelivery)
let securityLedgerRows = securityLedgerBookings(searchSecurity.id, document: securityLedgerDocument)
try require(
  securityLedgerRows == [portfolioTrade, historicDelivery],
  "Security history shows the portfolio side of a linked purchase once")
let securityPositions = try securityLedgerPositions(
  searchSecurity.id, document: securityLedgerDocument, date: "2025-01-04", costMethod: "fifo")
try require(
  Dictionary(
    uniqueKeysWithValues: securityPositions.holdings.compactMap { row in
      row.portfolioId.map { ($0, row.shares) }
    })
    == [firstPortfolio.id: "3", secondPortfolio.id: "1"],
  "Holdings are valued separately for each original portfolio")















var noteDocument = try parsePortfolioXML(
  String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8))
let noteSecurityId = noteDocument.securities[0].id
let protectedSplit = SecurityEvent(date: "2025-01-01", type: "STOCK_SPLIT", details: "2:1")
noteDocument.securities[0].events = [protectedSplit]
try changeSecurityNote(
  .save(date: "2025-01-02", message: "  Merker  "), securityId: noteSecurityId, original: nil,
  in: &noteDocument)
let noteXML = try exportPortfolioXML(noteDocument)
noteDocument = try parsePortfolioXML(
  noteXML.replacingOccurrences(
    of: "<details>Merker</details>",
    with: "<details>Merker</details><noteMetadata>behalten</noteMetadata>"))
guard let initialNotes = noteDocument.securities[0].events, initialNotes.count == 2 else {
  throw CheckFailure(description: "The note and split are missing after the XML round trip")
}
let noteReference = SecurityNoteReference(index: 1, event: initialNotes[1])
try require(
  noteReference.event.type == "NOTE" && noteReference.event.details == "Merker"
    && noteReference.event.sourcePath != nil && initialNotes[0].type == protectedSplit.type,
  "PP XML preserves the new security note alongside the existing split")
let escapedNote = "Bearbeitet & geprüft <Plan> \"Details\""
try changeSecurityNote(
  .save(date: "2025-01-04", message: escapedNote), securityId: noteSecurityId,
  original: noteReference, in: &noteDocument)
let changedNoteXML = try exportPortfolioXML(noteDocument)
noteDocument = try parsePortfolioXML(changedNoteXML)
guard let changedNotes = noteDocument.securities[0].events, changedNotes.count == 2 else {
  throw CheckFailure(description: "The edited security note is missing")
}
try require(
  changedNotes[1].date == "2025-01-04" && changedNotes[1].details == escapedNote
    && changedNoteXML.contains("&amp; geprüft &lt;Plan&gt;")
    && changedNoteXML.contains("<noteMetadata>behalten</noteMetadata>"),
  "Editing a note encodes text correctly and preserves unknown XML child metadata")
let protectedRemoval = Result {
  try changeSecurityNote(
    .remove, securityId: noteSecurityId,
    original: SecurityNoteReference(index: 0, event: changedNotes[0]), in: &noteDocument)
}
let staleNote = Result {
  try changeSecurityNote(
    .remove, securityId: noteSecurityId, original: noteReference, in: &noteDocument)
}
if case .failure = protectedRemoval, case .failure = staleNote {
  try require(
    noteDocument.securities[0].events == changedNotes,
    "The split and the concurrently edited note remain protected")
} else {
  throw CheckFailure(description: "A protected security event was removed")
}
try changeSecurityNote(
  .remove, securityId: noteSecurityId,
  original: SecurityNoteReference(index: 1, event: changedNotes[1]), in: &noteDocument)
let afterNoteRemoval = try parsePortfolioXML(exportPortfolioXML(noteDocument))
try require(
  afterNoteRemoval.securities[0].events?.map(\.type) == ["STOCK_SPLIT"],
  "Only the confirmed security note is removed after the XML round trip")







try runTypedLedgerOwnerChecks { try require($0, $1) }
try checkDashboardYearlyHeatmap()
try checkDashboardMonthlyHeatmap()

  }
}
