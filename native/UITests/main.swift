import Foundation
import PortfolioCore
import PortfolioIO

struct CheckFailure: Error, CustomStringConvertible {
  let description: String
}

var count = 0
@MainActor func require(_ result: @autoclosure () -> Bool, _ message: String) throws {
  guard result() else { throw CheckFailure(description: message) }
  count += 1
}
func approximate(_ value: Double?, _ expected: Double) -> Bool {
  value.map { abs($0 - expected) < 0.000001 } ?? false
}
func value(_ result: DashboardReportResult) -> Double? {
  guard case .number(let number) = result.report else { return nil }
  return number.value
}

try require(DashboardWidgetKind.allCases.count == 63, "Vollständiger Widget-Katalog")
try require(DashboardDataSeriesKind.allCases.count == 14, "Vollständiger Datenreihen-Katalog")
try require(DashboardClientSeries.allCases.count == 20, "Vollständiger Kundendatenreihen-Katalog")
try require(
  DashboardDataSeriesKind.parse("[+]Portfolio-PreTax-demo")?.kind == .portfolioWithAccountPretax,
  "Spezifische Präfixe haben Vorrang")
try require(
  DashboardScope.resolve("Client-PreTax-totals") == nil,
  "Nicht belegte Vorsteuerreihe ist explizit ausgeschlossen")

let referenceDate = WorkbenchFormat.day("2025-03-12")!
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
    == DashboardInterval(start: "2025-03-07", end: "2025-03-12"), "Handelstage über ein Wochenende")
try require(
  DashboardInterval.parse("F2025-02-30_2025-03-12", relativeTo: referenceDate) == nil,
  "Ungültiges Datum verworfen")
try require(
  DashboardInterval(start: "2025-02-13", end: "2025-03-12").completeMonths()
    == DashboardInterval(start: "2025-01-31", end: "2025-03-31"), "Monatshitze deckt Randmonate ab")

let raw = """
  <client><settings><configurationSets>
  <entry><string>PerformanceChartView-PICKER</string><config-set><configurations>
  <config><uuid>default</uuid><name>Standard</name><data>Client-totals</data></config>
  <config><uuid>custom</uuid><name>Vergleich</name><data>Client-totals;#337755;SOLID;false;2;true;#337755,[b]Securityb;#994422;DASH;false;2;true;#994422</data></config>
  </configurations></config-set></entry>
  </configurationSets></settings></client>
  """
let security = Security(
  id: "b", name: "Benchmark", currency: "EUR",
  prices: [
    Price(date: "2025-01-01", value: "100"), Price(date: "2025-01-03", value: "120"),
  ])
let account = Account(id: "a", name: "Verrechnung", currency: "EUR")
let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: "a")
let deposit = Transaction(
  id: "t", ownerType: "account", ownerId: "a", type: "DEPOSIT",
  date: "2025-01-02", amount: "1000", currency: "EUR", shares: "0")
let document = PortfolioDocument(
  securities: [security], accounts: [account], portfolios: [portfolio],
  transactions: [deposit], rawXml: raw,
  exchangeRates: [
    ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.2")
  ])
let interval = DashboardInterval(start: "2025-01-01", end: "2025-01-03")
var report = DashboardReportCache(document: document, costMethod: "fifo")
let total = report.evaluate(DashboardWidget(type: "TOTAL_SUM"), kind: .totalSum, interval: interval)
try require(approximate(value(total), 1_000), "Gesamtvermögen")
let savings = report.evaluate(DashboardWidget(type: "SAVINGS"), kind: .savings, interval: interval)
try require(approximate(value(savings), 1_000), "Nettoeinzahlungen")
let depot = report.evaluate(
  DashboardWidget(type: "TOTAL_SUM", configuration: ["DATA_SERIES": "Portfoliop"]), kind: .totalSum,
  interval: interval)
try require(approximate(value(depot), 0), "Reines Depot ohne Kontobestand")
let withAccount = report.evaluate(
  DashboardWidget(type: "TOTAL_SUM", configuration: ["DATA_SERIES": "[+]Portfoliop"]),
  kind: .totalSum, interval: interval)
try require(approximate(value(withAccount), 1_000), "Depot mit Verrechnungskonto")
let ratio = report.evaluate(
  DashboardWidget(type: "RATIO", configuration: ["SECONDARY_DATA_SERIES": "Accounta"]),
  kind: .ratio, interval: interval)
try require(approximate(value(ratio), 100), "Bewertungsverhältnis")
let exchange = report.evaluate(
  DashboardWidget(type: "EXCHANGE_RATE"), kind: .exchangeRate, interval: interval)
try require(approximate(value(exchange), 1.2), "Wechselkursanzeige")

let custom = report.evaluate(
  DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": "custom"]), kind: .returnChart,
  interval: interval)
if case .chart(let chart, isReturn: true) = custom.report {
  try require(
    chart.series.map(\.id) == ["Client-totals", "[b]Securityb"],
    "Referenzierte PP-Diagrammkonfiguration")
  try require(approximate(chart.series.last?.points.last?.value, 20), "Benchmarkdiagramm")
} else {
  throw CheckFailure(description: "Renditediagramm fehlt")
}
let chart = report.evaluate(
  DashboardWidget(type: "ASSET_CHART"), kind: .assetChart, interval: interval)
if case .chart(let chart, isReturn: false) = chart.report {
  try require(
    chart.series.last?.points.map(\.value) == [0, 1000, 0], "Tageszufluss im Vermögensdiagramm")
} else {
  throw CheckFailure(description: "Vermögensdiagramm fehlt")
}

let csv = parsePriceCSV("Datum;Kurs\r\n2025-01-01;100,12345678\r\n2025-01-03;121,25\r\n")
try require(csv.errors.isEmpty && csv.prices.count == 2, "Kursdatei einlesen")
var edited = security
edited.latest = Price(date: "2025-01-03", value: "119")
applyPriceCSV(csv.prices, to: &edited)
try require(
  edited.latest?.value == "121.25"
    && mergedQuotes(edited).map(\.value) == ["100.12345678", "121.25"],
  "Vorschauübernahme ersetzt historischen und gleichdatierten neuesten Kurs")
try require(
  parsePriceCSV(exportPriceCSV(mergedQuotes(edited))).prices == mergedQuotes(edited),
  "Kurs-CSV-Export lässt sich verlustfrei lesen")
let bookingCSV = exportCSV(document)
let importedBookings = parseCSV(
  bookingCSV, context: ImportContext(accountId: account.id, baseCurrency: "EUR"))
try require(
  importedBookings.errors.isEmpty && importedBookings.transactions.first?.amount == "1000",
  "Buchungs-CSV-Export lässt sich für ein Zielkonto lesen")

print("\(count) native Ansichts- und CSV-Prüfungen bestanden.")
