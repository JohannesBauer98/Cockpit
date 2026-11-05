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
let exactTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "09:43:27.123456789", preserving: "2025-03-01T09:43:27.123456789")
try require(exactTime == "2025-03-12T09:43:27.123456789", "Datum ändert keine Originalzeit")
let equivalentTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "09:43:00", preserving: "2025-03-01T09:43")
try require(equivalentTime == "2025-03-12T09:43", "Gleichwertige Zeit behält Originalformat")
let amendedTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "09:44:25,6", preserving: "2025-03-01T09:43")
try require(amendedTime == "2025-03-12T09:44:25.6", "Geänderte Uhrzeit mit Sekunden gespeichert")
let removedTime = try WorkbenchFormat.transactionDate(
  referenceDate, time: "", preserving: "2025-03-01T09:43:00.001")
try require(removedTime == "2025-03-12", "Uhrzeit lässt sich ausdrücklich löschen")
let newTime = try WorkbenchFormat.transactionDate(referenceDate, time: "08:07")
try require(newTime == "2025-03-12T08:07:00", "Neue Uhrzeit ohne Sekunden gespeichert")
let blankTime = try WorkbenchFormat.transactionDate(referenceDate, time: "")
try require(blankTime == "2025-03-12", "Neue Uhrzeit ist optional")
let invalidTime = try? WorkbenchFormat.transactionDate(referenceDate, time: "24:00")
try require(invalidTime == nil, "Ungültige Uhrzeit verworfen")

let fxPair = ForeignGrossDraft.pair(type: "BUY", securityCurrency: "USD", bookingCurrency: "eur")
try require(
  fxPair == CurrencyPair(base: "USD", quote: "EUR")
    && ForeignGrossDraft.pair(type: "DIVIDENDS", securityCurrency: "EUR", bookingCurrency: "EUR")
      == nil,
  "Fremdwährungsfelder erscheinen mit der Belegwährung und Kursrichtung")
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
  "FX-Kauf speichert Belegkurs und Brutto ohne Gebühren")
var foreignDividend = PortfolioCore.Transaction(
  id: "fxDiv", ownerType: "account", ownerId: "konto", type: "DIVIDENDS", date: "2025-03-12",
  amount: "90", currency: "EUR", shares: "1", securityId: "usd",
  units: [TransactionUnit(type: "TAX", amount: "10", currency: "EUR")])
try grossInput.apply(to: &foreignDividend, original: nil, pair: fxPair)
try require(
  foreignDividend.units.last?.amount == "100" && foreignDividend.units.last?.forexAmount == "110",
  "FX-Dividende speichert Brutto einschließlich Steuer")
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
try require(noteEdit.units == preserved.units, "Notizänderung erhält Originaleinheiten exakt")
var inconsistent = preserved
inconsistent.amount = "125"
let invalidGross: Void? = try? ForeignGrossDraft(original: preserved, pair: fxPair)
  .apply(to: &inconsistent, original: preserved, pair: fxPair)
try require(invalidGross == nil, "Widersprüchliche Änderungen an FX-Beträgen werden abgewiesen")
var missingGross = foreignBuy
missingGross.units.removeAll { $0.type == "GROSS_VALUE" }
let missingFXFields: Void? = try? ForeignGrossDraft().apply(
  to: &missingGross, original: nil, pair: fxPair)
try require(missingFXFields == nil, "Neue Fremdwährungsbuchung benötigt ausdrückliche Belegdaten")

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
  "Zahlungsmatrix gruppiert den Berichtszeitraum und erhält fehlende Beträge")
try require(
  matrixWithGap.transactionIds == ["first", "gap", "charge"]
    && matrixWithGap.csv("EUR").contains("\"Inaktive Anlagen\";0;Unbekannt;-2.05;Unbekannt"),
  "CSV und Buchungsreferenzen der Zahlungsmatrix")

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
  "Währungsübersicht enthält gültige gespeicherte Paare")
let dollar = currencies[1]
try require(
  dollar.rows(in: .quarter).map(\.id) == ["2025-05-09"]
    && dollar.rows(in: .year).map(\.id) == ["2024-11-02", "2025-05-09"]
    && currencies[0].observations.count == 1,
  "Historische Kursfilter relativ zum neuesten Kurs und gültige Datumswerte")
let currencyCSV = dollar.csv(dollar.rows(in: .quarter))
try require(
  currencyCSV
    == "\u{feff}Datum;Basiswährung;Kurswährung;Wechselkurs\r\n2025-05-09;EUR;USD;\"1.1234567890\"",
  "Kurs-CSV erhält den exakten gespeicherten Dezimaltext")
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
  "Kursdiagramm erhält Endpunkte und Ausschläge großer Reihen")
let converterAmount = try CurrencyConversionInput.amount("-1.234,50")
let converterPrecision = try? CurrencyConversionInput.amount("1,234")
try require(
  converterAmount == "-1234.5" && converterPrecision == nil,
  "Währungsumrechner versteht deutsche Beträge und Cent-Präzision")
let converter = try PortfolioFX(PortfolioDocument(exchangeRates: Array(savedRates.prefix(3))))
let converterMoney = try converter.convert("1", from: "EUR", to: "USD", date: "2024-11-03")
let unavailableCurrency = try converter.convert("1", from: "EUR", to: "CHF", date: "2024-11-03")
try require(
  converterMoney == "1" && unavailableCurrency == nil,
  "Historische Umrechnung nutzt letzten Kurs und Portfolio-Performance-Rundung")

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
  edited.latest?.value == "119"
    && edited.prices.map(\.value) == ["100.12345678", "121.25"],
  "Historien-CSV lässt den gleichdatierten letzten Kurs unverändert")
try require(
  parsePriceCSV(exportPriceCSV(edited.prices)).prices == edited.prices,
  "Historien-CSV lässt sich verlustfrei lesen")
try require(
  WorkbenchFormat.quote("0.12345678", "EUR") == "0,12345678 EUR",
  "Kursansicht zeigt acht Nachkommastellen")
let historicalOne = edited.prices[0]
let historicalTwo = edited.prices[1]
let originalLatest = edited.latest
var latestEdit = edited
try applyManualPrice(
  Price(date: historicalTwo.date, value: "119.87654321"), original: originalLatest,
  target: .latest, to: &latestEdit)
try require(
  latestEdit.latest?.value == "119.87654321" && latestEdit.prices == edited.prices,
  "Letzten Kurs getrennt am selben Datum bearbeiten")
try applyManualPrice(nil, original: latestEdit.latest, target: .latest, to: &latestEdit)
try require(
  latestEdit.latest == nil && latestEdit.prices == edited.prices,
  "Löschen des letzten Kurses erhält alle historischen Kurse")
var historyEdit = edited
try applyManualPrice(nil, original: historicalTwo, target: .history, to: &historyEdit)
try require(
  historyEdit.latest == originalLatest && historyEdit.prices == [historicalOne],
  "Löschen eines historischen Kurses erhält gleichdatierten letzten Kurs")
let replacement = Price(date: historicalTwo.date, value: "118")
var conflicting = edited
let unconfirmedCreation: Void? = try? applyManualPrice(
  replacement, original: nil, target: .history, to: &conflicting)
let unconfirmedMove: Void? = try? applyManualPrice(
  replacement, original: historicalOne, target: .history, to: &conflicting)
try require(
  unconfirmedCreation == nil && unconfirmedMove == nil && conflicting == edited,
  "Belegter Kurstag erfordert Bestätigung beim Anlegen und Verschieben")
try applyManualPrice(
  replacement, original: historicalOne, target: .history, replacing: historicalTwo,
  to: &conflicting)
try require(
  conflicting.prices == [replacement] && conflicting.latest == originalLatest,
  "Bestätigter Ersatz betrifft nur die Historie")
let outdatedConfirmation: Void? = try? applyManualPrice(
  Price(date: historicalTwo.date, value: "117"), original: nil, target: .history,
  replacing: historicalTwo, to: &conflicting)
let outdatedLatest: Void? = try? applyManualPrice(
  nil, original: Price(date: historicalTwo.date, value: "1"), target: .latest, to: &conflicting)
try require(
  outdatedConfirmation == nil && outdatedLatest == nil
    && conflicting.prices == [replacement] && conflicting.latest == originalLatest,
  "Zwischenzeitlich aktualisierte Kurse bleiben erhalten")
let bookingCSV = exportCSV(document)
let importedBookings = parseCSV(
  bookingCSV, context: ImportContext(accountId: account.id, baseCurrency: "EUR"))
try require(
  importedBookings.errors.isEmpty && importedBookings.transactions.first?.amount == "1000",
  "Buchungs-CSV-Export lässt sich für ein Zielkonto lesen")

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
  throw CheckFailure(description: "Kurslimitbericht fehlt")
}
let reminders = advanced.evaluate(
  DashboardWidget(type: "FOLLOW_UP", configuration: ["REPORTING_PERIOD": "FUTURE"]),
  kind: .followUp, interval: interval)
if case .rows(let rows) = reminders.report {
  try require(
    rows.count == 1 && rows[0].title.contains("Wiedervorlage"),
    "Wiedervorlage schließt den Stichtag ein")
} else {
  throw CheckFailure(description: "Wiedervorlagebericht fehlt")
}
let dividendEvents = advanced.evaluate(
  DashboardWidget(type: "DIVIDEND_EVENT_LIST"), kind: .dividendEvents, interval: interval)
if case .rows(let rows) = dividendEvents.report {
  try require(
    rows.count == 3 && rows[0].value.detail == "Ex- und Zahlungstag",
    "Gleichdatiertes Dividendenereignis nur einmal anzeigen")
} else {
  throw CheckFailure(description: "Dividendenereignisbericht fehlt")
}
let grouped = advanced.evaluate(
  DashboardWidget(type: "EARNINGS_BY_TAXONOMY"), kind: .earningsByTaxonomy, interval: interval)
if case .pie(let slices, _) = grouped.report {
  try require(slices.map(\.value) == [60, 40], "Erträge nach Gewicht und unzugeordnetem Rest")
} else {
  throw CheckFailure(description: "Klassifizierte Erträge fehlen")
}
let investments = advanced.evaluate(
  DashboardWidget(type: "HEATMAP_INVESTMENTS", configuration: ["NET_GROSS": "GROSS"]),
  kind: .investmentsHeatmap, interval: interval)
if case .heatmap(let months, _) = investments.report {
  try require(approximate(months.first?.value, 95), "Bruttoinvestition zieht Kaufgebühren ab")
} else {
  throw CheckFailure(description: "Investitionsübersicht fehlt")
}
try require(
  approximate(fireYears(current: 0, target: 120_000, savings: 1_000, annualReturn: 0), 10),
  "FIRE-Modell ohne Wertentwicklung")
try require(
  dashboardCent(Decimal(string: "1.235")!) == Decimal(string: "1.23"),
  "Centgenaue Halb-abwärts-Rundung")
try require(
  dashboardCent(Decimal(string: "-1.235")!) == Decimal(string: "-1.23"),
  "Negative Halb-abwärts-Rundung")

let monthlyCompounded = DashboardChartAggregation.monthly.aggregate(
  [("2025-01-02", 10), ("2025-01-03", 10), ("2025-02-01", 3)], compounding: true)
try require(
  monthlyCompounded.map(\.0) == ["2025-01-03", "2025-02-01"]
    && approximate(monthlyCompounded.first?.1, 21), "Monatsrenditen werden verkettet")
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
  "Kurslimit mit deutschem Dezimaltrenner bearbeiten")
try require(
  original.typedAttributes?[newDate]?.date == "2025-04-15"
    && definitions?.contains(where: { $0.id == newDate && $0.kind == "date" }) == true,
  "Wiedervorlage und Definition gemeinsam speichern")
try require(
  original.typedAttributes?["other"]?.sourcePath == "/opaque"
    && original.prices.last?.value == "130",
  "Unbekannte Attribute und zeitgleich geladene Kurse erhalten")
draft.update("limit") { $0.enabled = false }
definitions = classified.securityAttributeDefinitions
try draft.apply(to: &original, definitions: &definitions)
try require(
  original.typedAttributes?["limit"] == nil && original.typedAttributes?[newDate] != nil,
  "Nur das abgewählte Attribut entfernen")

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
    "Bruttowert bleibt bei unauflösbarer Gebührenwährung unbekannt")
} else {
  throw CheckFailure(description: "Bruttobericht fehlt")
}
let validNet = grossReport.evaluate(
  DashboardWidget(type: "EARNINGS"), kind: .earnings, interval: interval)
if case .earnings(_, _, let total, _, _) = validNet.report {
  try require(
    approximate(total, 100), "Nettoertrag bleibt trotz fremdwähriger Gebühreneinheit verfügbar")
} else {
  throw CheckFailure(description: "Nettobericht fehlt")
}

let syntheticURL = URL(fileURLWithPath: "reference/synthetic.xml")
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
        && approximate(rows[1].value.value, 50), "Wertbeiträge entsprechen PP-0.90-Referenz")
  } else {
    throw CheckFailure(description: "Wertbeitragsbericht fehlt")
  }
  let extended = comparator.evaluate(
    DashboardWidget(type: "PERFORMANCE_TOP_CONTRIBUTORS"),
    kind: .topContributors, interval: contributorInterval)
  if case .unavailable(let message) = extended.report {
    try require(
      message.contains("Beiträgen je Währung"), "Erweitertes Layout zeigt seine Einschränkung")
  } else {
    throw CheckFailure(description: "Erweitertes Layout wirkt vollständig")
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
    "Quartalsweise Zahlungskosten entsprechen Original-PP")
  let syntheticOverview = try calculateOverview(synthetic, options: reportOptions)
  let riskSeries = RiskReturnSeries.portfolio(
    syntheticOverview, name: "Gesamtportfolio", risk: calculateRisk(syntheticOverview.timeline))
  let twrPoint = riskSeries.point(returns: .twr, measure: .volatility)
  let irrPoint = riskSeries.point(returns: .irr, measure: .downside)
  try require(
    approximate(twrPoint?.performance, 12.227500000000036)
      && approximate(twrPoint?.volatility, 8.775182278106372),
    "Risiko-Rendite-Punkt entspricht PP-0.90-Referenz für TWR und Volatilität")
  try require(
    approximate(irrPoint?.performance, 26.35435760737739)
      && approximate(irrPoint?.volatility, 0.8255229331283658),
    "Risiko-Rendite-Punkt entspricht PP-0.90-Referenz für IZF und Semivolatilität")
  let comparison = loadRiskReturnComparisons(
    synthetic, options: reportOptions, includeSecurities: true,
    benchmarkId: synthetic.securities.first?.id)
  let benchmarkPoint = comparison.series.first { $0.kind == .benchmark }?
    .point(returns: .irr, measure: .volatility)
  try require(
    comparison.series.map(\.kind) == [.security, .benchmark]
      && approximate(benchmarkPoint?.performance, 57.54048693902616)
      && approximate(benchmarkPoint?.volatility, 22.414305164729326),
    "Getrennte Wertpapier- und PP-Referenz-Benchmark-Koordinaten")

  let trades = try collectClosedTrades(synthetic, options: reportOptions)
  let tradeRows = TradeReportRow.rows(trades)
  let tradeNames = ledgerNames(synthetic)
  let open = tradeRows.filter { $0.matches(.open, .all, search: "", names: tradeNames) }
  let closed = tradeRows.filter { $0.matches(.closed, .profit, search: "", names: tradeNames) }
  try require(
    open.count == 1 && open.first?.currentOrExit == "938.44" && open.first?.shares == "7.5",
    "Offene Trades enthalten Marktwert und Stückzahl")
  try require(
    closed.count == 1 && closed.first?.end != nil
      && tradeRows.filter { $0.matches(.closed, .loss, search: "", names: tradeNames) }.isEmpty,
    "Abgeschlossene Trades lassen sich nach Gewinn und Verlust filtern")
  try require(
    tradeRows.filter { $0.matches(.all, .all, search: "unbekannt", names: tradeNames) }.isEmpty,
    "Trade-Suche schränkt Wertpapier- und Depotnamen ein")
}

let groupURL = URL(fileURLWithPath: "reference/multi-group.xml")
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
    "Gemeinsam ausgewählte Konten und Depots zeigen PP-Gruppenvermögen und Rendite")
}

print("\(count) native Ansichts- und CSV-Prüfungen bestanden.")
