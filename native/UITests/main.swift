import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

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

if CommandLine.arguments.contains("--check-english") {
  try require(AppLanguage.current == .english, "Die gespeicherte Sprachkennung aktiviert Englisch")
  try require(AppSection.settings.title == "Settings", "Navigation lädt den englischen Katalog")
  try require(L10n.text("%@ fehlt.", "Name") == "Name is required.", "Formatierte Meldung auf Englisch")
  try require(L10n.text("Unbekannter Schlüssel") == "Unbekannter Schlüssel", "Deutscher Rückfall")
  print("\(count) Sprachprüfungen bestanden.")
  exit(EXIT_SUCCESS)
}

try require(AppLanguage.current == .german, "Die deutsche Oberfläche ist aktiv")
try require(AppSection.settings.title == "Einstellungen", "Deutscher Navigationstitel")

let firstChartDate = Date(timeIntervalSinceReferenceDate: 0)
let lastChartDate = Date(timeIntervalSinceReferenceDate: 300)
let sparseChartDates = [firstChartDate, lastChartDate]
try require(
  nearestChartValue(to: firstChartDate.addingTimeInterval(80), in: sparseChartDates) == firstChartDate
    && nearestChartValue(to: firstChartDate.addingTimeInterval(220), in: sparseChartDates)
      == lastChartDate,
  "Die Auswahl rastet auch zwischen unregelmäßigen Kurstagen am nächsten Messpunkt ein")
var chartSelection = ChartSelection<Date>()
chartSelection.hover(firstChartDate)
try require(chartSelection.value == firstChartDate, "Zeiger zeigt den gewählten Diagrammwert")
chartSelection.togglePin(firstChartDate)
chartSelection.hover(lastChartDate)
chartSelection.hover(nil)
try require(chartSelection.value == firstChartDate, "Fixierter Wert übersteht Zeigerbewegungen")
chartSelection.togglePin(firstChartDate)
chartSelection.hover(nil)
try require(chartSelection.value == nil, "Erneuter Klick löst die fixierte Auswahl")

let chartAmounts = [-240.0, 0, 120]
let trendScale = chartTrendScale(chartAmounts)
let scaledAmounts = chartAmounts.map { $0 * 100 }
try require(
  chartAmounts.map { $0 / trendScale } == [-1, 0, 0.5]
    && scaledAmounts.map { $0 / chartTrendScale(scaledAmounts) } == [-1, 0, 0.5]
    && chartTrendScale([0, .nan, .infinity]) == 1,
  "Der relative Diagrammverlauf bewahrt Vorzeichen und Verhältnisse unabhängig von der Betragshöhe")

try checkAssetVisibility()

try require(DashboardWidgetKind.allCases.count == 63, "Vollständiger Widget-Katalog")

try require(DashboardDataSeriesKind.allCases.count == 14, "Vollständiger Datenreihen-Katalog")
try require(DashboardClientSeries.allCases.count == 20, "Vollständiger Kundendatenreihen-Katalog")
try require(
  DashboardDataSeriesKind.parse("[+]Portfolio-PreTax-demo")?.kind == .portfolioWithAccountPretax,
  "Spezifische Präfixe haben Vorrang")
try require(
  DashboardScope.resolve("Client-PreTax-totals") == nil,
  "Nicht belegte Vorsteuerreihe ist explizit ausgeschlossen")

let searchSecurity = Security(
  id: "sec", name: "Äpfel SE", currency: "USD", isin: "US1234567890", ticker: "APPL")
let euroAccount = Account(id: "eur", name: "Abrechnung", currency: "EUR")
let dollarAccount = Account(id: "usd", name: "Dollarreserve", currency: "USD")
let firstPortfolio = Portfolio(id: "p1", name: "Langfristig", referenceAccountId: euroAccount.id)
let secondPortfolio = Portfolio(id: "p2", name: "Reise", referenceAccountId: dollarAccount.id)
let cashTrade = PortfolioCore.Transaction(
  id: "cashBuy", ownerType: "account", ownerId: dollarAccount.id, type: "BUY",
  date: "2025-01-02T09:15", amount: "100", currency: "USD", shares: "0", securityId: "sec",
  note: "Teilposition für Reise", crossEntryId: "pair")
let portfolioTrade = PortfolioCore.Transaction(
  id: "portfolioBuy", ownerType: "portfolio", ownerId: secondPortfolio.id, type: "BUY",
  date: cashTrade.date, amount: "100", currency: "USD", shares: "1", securityId: "sec",
  note: cashTrade.note, crossEntryId: "pair")
let lookupDocument = PortfolioDocument(
  securities: [searchSecurity], accounts: [euroAccount, dollarAccount],
  portfolios: [firstPortfolio, secondPortfolio], transactions: [cashTrade, portfolioTrade])
let cashDefaults = BookingDefaults(
  lookupDocument, context: BookingContext(owner: .account(dollarAccount.id), type: "DIVIDENDS"))
try require(
  cashDefaults.ownerType == "account" && cashDefaults.ownerId == dollarAccount.id
    && cashDefaults.type == "DIVIDENDS" && cashDefaults.currency == "USD"
    && cashDefaults.peerAccountId.isEmpty,
  "Buchung aus dem Kontojournal übernimmt Konto, Währung und Buchungsart")
let depotDefaults = BookingDefaults(
  lookupDocument, context: BookingContext(owner: .portfolio(secondPortfolio.id), type: "SELL"))
try require(
  depotDefaults.ownerType == "portfolio" && depotDefaults.ownerId == secondPortfolio.id
    && depotDefaults.type == "SELL" && depotDefaults.currency == "USD"
    && depotDefaults.peerAccountId == dollarAccount.id,
  "Buchung aus dem Depotjournal übernimmt Depot und Verrechnungskonto")
let scopedDefaults = BookingDefaults(lookupDocument, context: BookingContext(type: "INTEREST"))
let unsupportedDefaults = BookingDefaults(
  lookupDocument, context: BookingContext(owner: .account(euroAccount.id), type: "TRANSFER_IN"))
try require(
  scopedDefaults.ownerType == "account" && scopedDefaults.type == "INTEREST"
    && unsupportedDefaults.ownerId == euroAccount.id && unsupportedDefaults.type == "DEPOSIT",
  "Buchungsfilter wählen passende Bereiche und erlaubte Buchungsarten")
try require(
  editableTransaction(cashTrade, in: lookupDocument) == portfolioTrade,
  "Kontoseite eines Kaufs führt zur verknüpften Depotbuchung")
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
  "Globale Suche bietet Ansichten und Synonyme")
try require(
  searchIndex.results(matching: "apfel").first?.id == .security("sec")
    && searchIndex.results(matching: "US1234567890").first?.id == .security("sec")
    && searchIndex.results(matching: "Dollarreserve").first?.id == .account(dollarAccount.id)
    && searchIndex.results(matching: "reise depot").first?.id == .portfolio(secondPortfolio.id),
  "Globale Suche priorisiert Stammdaten und findet Wertpapiere ohne Umlaut")
let transactionMatches = searchIndex.results(matching: "kauf appl 2025-01-02 reise")
try require(
  Set(transactionMatches.map(\.id)) == [.transaction("cashBuy"), .transaction("portfolioBuy")]
    && searchIndex.results(matching: "unbekannter Name").isEmpty,
  "Globale Suche findet Buchungen über mehrere Felder")
let privateSearchIndex = WorkbenchSearchIndex(
  document: lookupDocument, sections: [], hidesFinancialValues: true)
let privateTransactions = privateSearchIndex.results(matching: "kauf appl")
try require(
  Set(privateTransactions.map(\.id)) == [.transaction("cashBuy"), .transaction("portfolioBuy")]
    && privateTransactions.allSatisfy {
      !$0.subtitle.contains("100") && !$0.subtitle.contains("Teilposition")
    },
  "Ausgeblendete Buchungswerte und Notizen fehlen in den Suchergebnissen; die Navigation bleibt möglich")
try require(
  !searchIndex.results(matching: "100").isEmpty
    && privateSearchIndex.results(matching: "100").isEmpty
    && privateSearchIndex.results(matching: "Teilposition").isEmpty,
  "Die Suche verrät ausgeblendete Beträge und Notizen auch nicht über die Trefferliste")
try require(
  discoveryCurrency("USD") == "USD" && discoveryCurrency(nil) == nil
    && discoveryCurrency("GBp") == nil && discoveryCurrency("EUR ") == nil,
  "Online-Fund ohne eindeutige Kurswährung benötigt eine ausdrückliche Auswahl")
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
  "Online-Suche unterscheidet vorhandene ISIN- und Ticker-Treffer")

@MainActor func checkSecurityDiscoveryProviders() throws {
  try require(
    SecurityDiscoveryProvider.allCases.map(\.rawValue) == [
      "PP", "YAHOO", "TWELVEDATA", "FINNHUB-CANDLE", "EODHISTORICALDATA", "LEEWAY", "COINGECKO",
      "DIVVYDIARY",
    ], "Alle acht Suchanbieter sind separat auswählbar")
  var keyReads: [QuoteAPIProvider] = []
  let publicKeys = try [SecurityDiscoveryProvider.portfolioPerformance, .yahoo].map { provider in
    try provider.credential { id in
      keyReads.append(id)
      return "unused-fixture"
    }
  }
  try require(
    keyReads.isEmpty && publicKeys.allSatisfy { $0 == nil },
    "PP und Yahoo lesen keinen Schlüsselbund-Eintrag")
  let optionalKey = try SecurityDiscoveryProvider.coinGecko.credential { id in
    keyReads.append(id)
    return nil
  }
  try require(
    optionalKey == nil && keyReads == [.coinGecko],
    "CoinGecko kann mit optionalem Demo-Schlüssel suchen")
  keyReads = []
  let required = SecurityDiscoveryProvider.allCases.filter(\.requiresKey)
  for provider in required {
    _ = try provider.credential { id in
      keyReads.append(id)
      return "fixture"
    }
  }
  let missingKey = Result { try SecurityDiscoveryProvider.finnhub.credential { _ in nil } }
  guard case .failure = missingKey else {
    throw CheckFailure(description: "Suchanfrage ohne Pflichtschlüssel wurde freigegeben")
  }
  try require(
    keyReads == [.twelveData, .finnhub, .eodHistoricalData, .leeway, .divvyDiary],
    "Pflichtschlüssel sind dem Suchanbieter zugeordnet, ein fehlender Schlüssel stoppt die Suche")
  let leewayISIN = try SecurityDiscoveryProvider.leeway.searchQuery(" xx123456789q ")
  let divvyISIN = try SecurityDiscoveryProvider.divvyDiary.searchQuery(" us0378331005 ")
  try require(
    leewayISIN == "XX123456789Q" && divvyISIN == "US0378331005"
      && (try? SecurityDiscoveryProvider.divvyDiary.searchQuery("Apple")) == nil
      && (try? SecurityDiscoveryProvider.leeway.searchQuery("US0378331006")) == nil,
    "ISIN-Suchfelder normalisieren Eingaben und nutzen Leeways Originalprüfung inklusive Prefix-Ausnahme"
  )

  let price = Price(date: "2025-03-06", value: "123.45")
  let details = LatestQuoteDetails(high: "124", low: "121", volume: "0")
  let eod = discoveredSecurity(
    SecuritySearchResult(
      provider: "EODHISTORICALDATA", symbol: "TEST.US", name: "Beispiel", currency: "USD",
      latest: price, latestDetails: details), id: "search-eod")
  let differentCurrency = discoveryInitialQuote(
    eod.latest, details: eod.latestDetails, sourceCurrency: eod.currency, confirmedCurrency: "EUR")
  try require(
    eod.currency == "USD" && eod.latest == price && eod.latestDetails == details
      && differentCurrency.price == nil && differentCurrency.details == nil,
    "EOD-Suchkurs und Details bleiben an ihre ursprüngliche Währung gebunden")
  let uncertain = discoveredSecurity(
    SecuritySearchResult(
      provider: "EODHISTORICALDATA", symbol: "TEST.L", name: "Notierung", currency: "GBp",
      latest: price, latestDetails: details))
  let coin = discoveredSecurity(
    SecuritySearchResult(
      provider: "COINGECKO", symbol: "BTC", name: "Bitcoin",
      feedProperties: ["COINGECKOCOINID": "bitcoin"], latestFeed: "MANUAL"))
  let divvy = discoveredSecurity(
    SecuritySearchResult(
      provider: "MANUAL", symbol: "TEST", name: "Ausschüttung", currency: "EUR",
      isin: "US0378331005", wkn: "865985"))
  try require(
    uncertain.currency.isEmpty && uncertain.latest == nil && uncertain.latestDetails == nil
      && coin.currency.isEmpty && coin.latestFeed == "MANUAL"
      && coin.feedProperties?["COINGECKOCOINID"] == "bitcoin"
      && divvy.feed == "MANUAL" && divvy.wkn == "865985",
    "Unklare Kurswährung erfordert Wahl, Coin-ID und manuelle Divvy-Kursquelle bleiben erhalten")
  let project = UUID()
  let generation = UUID()
  let request = SecurityDiscoveryRequest(
    project: project, generation: generation, provider: .finnhub, query: "TEST")
  try require(
    request
      == SecurityDiscoveryRequest(
        project: project, generation: generation, provider: .finnhub, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: UUID(), generation: generation, provider: .finnhub, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: project, generation: UUID(), provider: .finnhub, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: project, generation: generation, provider: .yahoo, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: project, generation: generation, provider: .finnhub, query: "OTHER"),
    "Projektwechsel, Abbruch, Anbieterwechsel und neue Eingabe verwerfen alte Suchtreffer")

  let partial = SecuritySearchResponse(
    results: [SecuritySearchResult(provider: "YAHOO", symbol: "TEST", name: "Treffer")],
    warnings: ["Yahoo-Symbolsuche war vorübergehend nicht verfügbar."], moreResultsAvailable: true)
  let answer = SecurityDiscoveryAnswer(request: request, response: partial)
  try require(
    answer.matching(request) == partial && answer.matching(request)?.results.count == 1,
    "Teilantwort hält echte Treffer, Warnung und nicht auswählbaren Weitere-Treffer-Hinweis getrennt"
  )
  let staleRequests = [
    SecurityDiscoveryRequest(
      project: UUID(), generation: generation, provider: .finnhub, query: "TEST"),
    SecurityDiscoveryRequest(
      project: project, generation: UUID(), provider: .finnhub, query: "TEST"),
    SecurityDiscoveryRequest(
      project: project, generation: generation, provider: .yahoo, query: "TEST"),
    SecurityDiscoveryRequest(
      project: project, generation: generation, provider: .finnhub, query: "OTHER"),
  ]
  try require(
    staleRequests.allSatisfy { answer.matching($0) == nil },
    "Treffer, Teilantwortwarnung und Weitere-Treffer-Hinweis verschwinden gemeinsam bei Wechsel oder Abbruch"
  )
  let original = partial.results[0]
  var updated = original
  updated.name = "Aktualisierter Treffer"
  updated.feedURL = "https://example.invalid/new"
  let refreshed = SecurityDiscoveryAnswer(
    request: request, response: SecuritySearchResponse(results: [updated]))
  let currentRow = refreshed.result(id: original.id, matching: request).map {
    discoveredSecurity($0)
  }
  try require(
    currentRow?.name == updated.name && currentRow?.feedUrl == updated.feedURL
      && refreshed.result(id: "unbekannt", matching: request) == nil
      && staleRequests.allSatisfy { refreshed.result(id: original.id, matching: $0) == nil },
    "Übernahme löst gleiche Treffer-ID im aktuellen gestempelten Ergebnis mit neuen Metadaten auf"
  )
}

try checkSecurityDiscoveryProviders()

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
  <entry><string>StatementOfAssetsHistoryView-PICKER</string><config-set><configurations>
  <config><uuid>asset-default</uuid><name>Verlauf und Zuflüsse</name><data>Client-totals,Client-transferals</data></config>
  <config><uuid>asset-custom</uuid><name>Nur Vermögen</name><data>Client-totals</data></config>
  </configurations></config-set></entry>
  </configurationSets></settings></client>
  """
let chartSettings = try parsePortfolioXML(raw.replacingOccurrences(
  of: "<client>", with: "<client><version>70</version><baseCurrency>EUR</baseCurrency>"))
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
  ], chartProfiles: chartSettings.chartProfiles)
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

let importedChartCatalog = DashboardChartCatalog(chartSettings.chartProfiles)
try require(
  importedChartCatalog.profiles(isReturn: true).map(\.id) == ["default", "custom"]
    && importedChartCatalog.profiles(isReturn: false).map(\.id) == ["asset-default", "asset-custom"],
  "Diagrammprofile sind je Widget-Typ in Originalreihenfolge auswählbar")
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
    "Explizites Profil wird verwendet, fremde UUID zeigt das erste passende Originalprofil")
} else {
  throw CheckFailure(description: "Diagrammprofil wurde nicht berechnet")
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
  "Widget-Profilwechsel speichert nur die Referenz und erhält Original-Diagrammdaten im XML")

@MainActor func checkSavedChartProfileEditor() throws {
  let id = "10000000-0000-4000-8000-000000000002"
  let copyID = "10000000-0000-4000-8000-000000000003"
  var workspace = PortfolioDocument(
    securities: [security], accounts: [account], portfolios: [portfolio], transactions: [deposit])
  var profile = ChartProfileDraft.create(.performance, name: " Vergleich ", id: id)
  try ChartProfileDraft.add("[b]Securityb", to: &profile, in: workspace)
  let additions = chartProfileSeries(profile)
  try require(
    additions.map(\.id) == ["Client-totals", "[b]Securityb"]
      && additions.allSatisfy { $0.fields.count == 7 && $0.visible == true },
    "Ein natives Projekt legt Original-Wirefelder für Portfolio und Benchmark an")
  try ChartProfileDraft.move(1, offset: -1, in: &profile, document: workspace)
  try require(
    chartProfileSeries(profile).map(\.raw) == additions.reversed().map(\.raw),
    "Umsortieren verändert keine Format- oder Stildaten")
  try ChartProfileDraft.setVisibility(false, at: 1, in: &profile, document: workspace)
  let hidden = chartProfileSeries(profile)
  try require(
    hidden[0] == additions[1] && hidden[1].visible == false
      && hidden[1].fields.enumerated().filter { $0.offset != 5 }.map(\.element)
        == additions[0].fields.enumerated().filter { $0.offset != 5 }.map(\.element),
    "Sichtbarkeit schreibt nur das Originalfeld der gewählten Reihe")
  let copy = try ChartProfileDraft.duplicate(
    profile, name: "Kopie", in: workspace, id: copyID)
  try require(
    copy.id != profile.id && copy.sourcePath == nil && copy.seriesWire == profile.seriesWire,
    "Duplikat erhält eine eigene Identität und bewahrt Reihenreihenfolge und Stil")
  let stamp = DocumentStamp(identity: UUID(), revision: 0)
  let other = DocumentStamp(identity: UUID(), revision: 0)
  let stale: Void? = try? ChartProfileDraft.save(
    [profile], expected: stamp, current: other, to: &workspace)
  let later = DocumentStamp(identity: stamp.identity, revision: 1)
  let revisionConflict: Void? = try? ChartProfileDraft.save(
    [profile], expected: stamp, current: later, to: &workspace)
  try require(
    stale == nil && revisionConflict == nil && workspace.chartProfiles == nil,
    "Fremdes Projekt und neuerer Stand bleiben unverändert")
  try ChartProfileDraft.save([profile, copy], expected: stamp, current: stamp, to: &workspace)
  try require(
    workspace.rawXml == nil && workspace.chartProfiles?.first?.name == "Vergleich",
    "Profilname wird im nativen Dokument ohne XML-Vorlage gespeichert")

  let options = OverviewOptions(date: "2025-01-03", from: "2025-01-01")
  let request = ReportAnalysisRequest(document: workspace, scope: .account("a"), options: options)
  let rendered = try renderPerformanceChartProfile(id, request: request)
  let prepared = try request.prepare()
  let expected = try calculateBenchmark(prepared.document, securityId: "b", options: prepared.options)
  guard case .chart(let comparison, isReturn: true) = rendered.report else {
    throw CheckFailure(description: "Natives Profil fehlt in der Renditeansicht")
  }
  try require(
    comparison.series.map(\.id) == ["[b]Securityb"]
      && comparison.series[0].points.map(\.id) == expected.timeline.map(\.date)
      && comparison.series[0].points.map(\.value) == expected.timeline.map(\.returnPercent),
    "Renditeansicht zeigt die sichtbare Benchmark mit demselben Konto-Scope wie der Benchmark-Tab")

  let widget = DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": id])
  workspace.dashboards = [
    Dashboard(id: "profile-dashboard", name: "Vergleich", columns: [
      DashboardColumn(widgets: [widget])
    ])
  ]
  let blockedWithoutXML: Void? = try? validateChartProfileRemoval(id, from: workspace)
  try require(blockedWithoutXML == nil, "Dashboard schützt benutztes Profil schon vor XML-Export")
  let exported = try exportPortfolioXML(workspace)
  let reread = try parsePortfolioXML(exported)
  try require(
    reread.chartProfiles?.map(\.id) == [id, copyID]
      && reread.chartProfiles?.map(\.seriesWire) == [profile.seriesWire, copy.seriesWire]
      && reread.dashboards[0].columns[0].widgets[0].configuration["CONFIG_UUID"] == id,
    "Native Profile und Dashboard-Verweis überstehen den echten PP-XML-Rundlauf")
  var cache = DashboardReportCache(document: reread, costMethod: "fifo")
  let dashboard = cache.evaluate(
    reread.dashboards[0].columns[0].widgets[0], kind: .returnChart,
    interval: DashboardInterval(start: "2025-01-01", end: "2025-01-03"))
  guard case .chart(let dashboardChart, isReturn: true) = dashboard.report else {
    throw CheckFailure(description: "Exportiertes Diagrammprofil erreicht das Dashboard nicht")
  }
  try require(
    dashboardChart.series.map(\.id) == ["[b]Securityb"]
      && approximate(dashboardChart.series[0].points.last?.value, 20),
    "Dashboard rendert dieselbe gespeicherte Profilauswahl nach XML-Import")
  let blocked: Void? = try? validateChartProfileRemoval(id, from: reread)
  let allowed: Void? = try? validateChartProfileRemoval(copyID, from: reread)
  try require(blocked == nil && allowed != nil, "Nur das unbenutzte Profil ist löschbar")

  var opaque = profile
  opaque.seriesWire += ",Securityb;#123456;FUTURE_STYLE;false;2;true;#123456"
  let originalOpaque = opaque
  let opaqueMove: Void? = try? ChartProfileDraft.move(
    0, offset: 1, in: &opaque, document: workspace)
  let opaqueCopy = try? ChartProfileDraft.duplicate(opaque, name: "Kopie", in: workspace)
  try require(
    opaqueMove == nil && opaqueCopy == nil && opaque == originalOpaque,
    "Wertpapier-Positionsreihe ist vom Benchmark getrennt und schützt gemischte Profile")
  var assets = ChartProfileDraft.create(.assets, name: "Vermögen")
  try ChartProfileDraft.add("Client-interest", to: &assets, in: workspace)
  let benchmarkInAssets: Void? = try? ChartProfileDraft.add("[b]Securityb", to: &assets, in: workspace)
  try require(
    chartProfileSeries(assets).map(\.id) == ["Client-totals", "Client-transferals", "Client-interest"]
      && benchmarkInAssets == nil && ChartProfileDraft.options(.assets, in: workspace).count == 19,
    "Vermögensprofile bieten belegte Mandantenreihen und keine Benchmark-Kursrendite")
  var standard = ChartProfile(id: "standard", set: .performance, name: "Standard", seriesWire: "")
  let standardRows = chartProfileSeries(ChartProfileDraft.withDefaults(standard))
  try require(
    standard.seriesWire.isEmpty && standardRows.map(\.id) == ["Client-totals"],
    "Leeres importiertes Profil zeigt die Vorgabe im Editor ohne den Rohwert umzuschreiben")
  try ChartProfileDraft.setVisibility(false, at: 0, in: &standard, document: workspace)
  try require(
    chartProfileSeries(standard).first?.visible == false,
    "Bewusstes Ausblenden der Vorgabe speichert eine sichtbarkeitsfähige Originalreihe")

  struct BenchmarkGolden: Decodable {
    struct Row: Decodable {
      let securityId: String
      let start: String
      let end: String
      let `return`: String
    }
    let benchmarks: [Row]
  }
  let late = try JSONDecoder().decode(
    BenchmarkGolden.self,
    from: Data(contentsOf: URL(fileURLWithPath: "reference/benchmark-late.pp-0.90.0.json")))
    .benchmarks[0]
  var lateDocument = try parsePortfolioXML(
    String(contentsOfFile: "reference/benchmark-late.xml", encoding: .utf8))
  var lateProfile = ChartProfileDraft.create(.performance, name: "Später Einstieg")
  let benchmarkID = "[b]Security" + late.securityId
  try ChartProfileDraft.add(benchmarkID, to: &lateProfile, in: lateDocument)
  try ChartProfileDraft.save([lateProfile], expected: stamp, current: stamp, to: &lateDocument)
  let lateResult = try renderPerformanceChartProfile(
    lateProfile.id,
    request: ReportAnalysisRequest(
      document: lateDocument, scope: .client,
      options: OverviewOptions(date: "2025-06-30", from: "2024-12-31")))
  guard case .chart(let lateChart, isReturn: true) = lateResult.report,
    let lateSeries = lateChart.series.first(where: { $0.id == benchmarkID }),
    let expectedPercent = Double(late.return)
  else { throw CheckFailure(description: "Spät startende Original-Benchmark fehlt") }
  try require(
    lateSeries.points.first?.id == late.start && lateSeries.points.last?.id == late.end
      && approximate(lateSeries.points.last?.value, expectedPercent * 100),
    "Gespeichertes Profil zeigt die tatsächlichen Benchmark-Grenzen und Rendite aus PP 0.90")
}

try checkSavedChartProfileEditor()

@MainActor func checkCommentedChartProfileSave() throws {
  let xml = """
    <client><version>70</version><baseCurrency>EUR</baseCurrency>
    <settings><configurationSets>
    <entry><string>PerformanceChartView-PICKER</string><config-set><configurations>
    <config><uuid>11111111-1111-4111-8111-111111111111</uuid>
    <name>Original<!-- geschützte Metadaten -->Name</name><data>Client-totals</data></config>
    </configurations></config-set></entry>
    </configurationSets></settings></client>
    """
  let original = try parsePortfolioXML(xml)
  guard var renamed = original.chartProfiles?.first else {
    throw CheckFailure(description: "Kommentiertes Originalprofil fehlt")
  }
  renamed.name = "Umbenannt"
  let stamp = DocumentStamp(identity: UUID(), revision: 0)
  var committed = original
  do {
    var candidate = committed
    try ChartProfileDraft.save([renamed], expected: stamp, current: stamp, to: &candidate)
    try validateChartProfileReferences(candidate)
    committed = candidate
  } catch {
    try require(
      error.localizedDescription.contains("XML-Kommentar"),
      "Speichervorprüfung erklärt die eingebetteten Kommentar-Metadaten")
  }
  try require(
    committed == original && (try? exportPortfolioXML(committed)) == xml,
    "Abgewiesenes Umbenennen lässt Profil und vollständiges Original-XML unverändert")
}

try checkCommentedChartProfileSave()

@MainActor func checkChartProfileStyles() throws {
  struct Original: Decodable {
    struct Row: Decodable {
      let id: String
      let stroke: String
      let width: Int
      let showArea: Bool
      let visible: Bool
      let color: String
      let negativeColor: String
      let line: Bool
    }
    struct Sample: Decodable {
      let id: String
      let isReturn: Bool
      let wire: String
      let rows: [Row]?
      let error: String?
    }
    let lineStyles: [String]
    let cases: [Sample]
  }
  let original = try JSONDecoder().decode(
    Original.self, from: Data(contentsOf: URL(fileURLWithPath: "reference/chart-profile-style.pp-0.90.0.json")))
  let originalStrokePatterns: [String: [Double]] = [
    "NONE": [], "SOLID": [], "DASH": [3, 1], "DOT": [1, 1],
    "DASHDOT": [3, 1, 1, 1], "DASHDOTDOT": [3, 1, 1, 1, 1, 1],
  ]
  try require(
    original.cases.count == 21
      && Set(original.lineStyles) == Set(DashboardChartStroke.allCases.map(\.rawValue)),
    "21 PP-Stilfälle decken alle sechs originalen Linienarten ab")
  let document = try parsePortfolioXML(
    String(contentsOfFile: "reference/payments-charges.xml", encoding: .utf8))
  let interval = DashboardInterval(start: "2024-12-31", end: "2025-06-30")
  func render(_ wire: String, isReturn: Bool) throws -> DashboardChartOutput {
    let kind: DashboardWidgetKind = isReturn ? .returnChart : .assetChart
    let profile = ChartProfile(
      id: "styles", set: isReturn ? .performance : .assets, name: "Stile", seriesWire: wire)
    var scoped = document
    scoped.chartProfiles = [profile]
    var cache = DashboardReportCache(document: scoped, costMethod: "fifo")
    let result = cache.evaluate(
      DashboardWidget(type: kind.rawValue, configuration: ["CONFIG_UUID": profile.id]),
      kind: kind, interval: interval)
    guard case .chart(let output, let rendersReturn) = result.report, rendersReturn == isReturn else {
      throw CheckFailure(description: "Gespeicherter Stil erreicht Diagramm nicht")
    }
    try require(
      scoped.chartProfiles == [profile] && output.usesProfileStyles,
      "Renderer interpretiert Stile ohne den Original-Wirewert zu ändern")
    return output
  }
  func rgb(_ hex: String) -> UInt32? { UInt32(hex.dropFirst(), radix: 16) }

  for sample in original.cases {
    let output = try render(sample.wire, isReturn: sample.isReturn)
    if sample.error != nil {
      try require(
        !output.warnings.isEmpty && output.series.count == 1,
        "Fehler im Originalstil \(sample.id) bleibt nativ sichtbar und geschützt")
      continue
    }
    if sample.id == "defaults-unresolved-performance" {
      try require(
        output.series.isEmpty && !output.warnings.isEmpty,
        "Ungeklärte Datenreihe erhält keine irreführende Ersatzrendite")
      continue
    }
    let visible = (sample.rows ?? []).filter(\.visible)
    try require(
      output.series.map(\.id) == visible.map(\.id),
      "Originale Sichtbarkeit und Legendenreihenfolge in \(sample.id)")
    for (series, row) in zip(output.series, visible) {
      let width = Double(max(1, row.width))
      try require(
        series.stroke.rawValue == row.stroke && series.width == width && series.bar == !row.line
          && series.area == (row.line && row.showArea && row.stroke != "NONE")
          && series.drawsMarks == (!series.points.isEmpty && (!row.line || row.stroke != "NONE"))
          && series.stroke.dashPattern(width: width)
            == originalStrokePatterns[row.stroke]?.map { $0 * width },
        "Strich, Cocoa-Muster, Breite, Fläche und Markierung folgen PP in \(sample.id)")
      if row.color == "#336699" {
        try require(
          series.color == rgb(row.color)
            && series.negativeBarColor == (series.signedBars ? rgb(row.negativeColor) : nil),
          "Explizite Farben und Legacy-Negativfarbe in \(sample.id)")
      } else if !sample.wire.isEmpty {
        try require(
          series.color == nil && series.negativeBarColor == nil,
          "Legacy-Stilgruppe verwendet die Themefarben statt unvollständiger Felder")
      }
    }
  }

  let signed = try render(
    "Client-delta_percentage;#336699;SOLID;false;2;true;#aa0022,Client-totals",
    isReturn: true)
  guard let daily = signed.series.first else {
    throw CheckFailure(description: "Periodenrendite mit getrennten Farben fehlt")
  }
  try require(
    daily.signedBars && daily.points.contains(where: { $0.value < 0 })
      && daily.points.contains(where: { $0.value > 0 })
      && daily.points.contains(where: { $0.value == 0 })
      && daily.points.allSatisfy {
        daily.colorCode(for: $0.value, dark: false) == ($0.value < 0 ? 0xaa0022 : 0x336699)
      },
    "Vorzeichenfarben werden an tatsächlich negativen, positiven und Null-Punkten angewandt")
  let legacy = try render("Client-delta_percentage", isReturn: true)
  try require(
    legacy.series.first?.colorCode(for: 1, dark: false) == 0x3c97da
      && legacy.series.first?.colorCode(for: -1, dark: false) == 0xfd9c52
      && legacy.series.first?.colorCode(for: 1, dark: true) == 0x4da6ff
      && legacy.series.first?.colorCode(for: -1, dark: true) == 0xffb366
      && legacy.series.first?.points.map(\.value) == daily.points.map(\.value),
    "Legacy-Rendite nutzt Themefarben und behält alle Finanzpunkte")
  let equalColors = try render(
    "Client-delta_percentage;#336699;SOLID;false;2;true", isReturn: true)
  try require(
    equalColors.series.first?.colorCode(for: -1, dark: false) == 0x336699,
    "Älterer vollständiger Stil verwendet ohne siebtes Feld die Primärfarbe für Minuswerte")

  let layers = try render(
    "Client-totals,Client-interest;#336699;DOT;true;3;true;#aa0022,Client-invested_capital,"
      + "Client-fees,Client-dividends;#336699;SOLID;false;2;false,Client-absolute_delta",
    isReturn: false)
  let legend = layers.series.map(\.id)
  let plot = layers.plotLayers
  try require(
    legend == [
      "Client-totals", "Client-interest", "Client-invested_capital", "Client-fees",
      "Client-absolute_delta",
    ] && plot.map(\.id) == [
      "Client-fees", "Client-interest", "Client-absolute_delta", "Client-invested_capital",
      "Client-totals",
    ] && plot.map(\.paletteIndex) == [3, 1, 4, 2, 0]
      && plot.map(\.groupedBar) == [true, true, false, false, false]
      && plot.map(\.markZ) == [1, 3, 5, 7, 9] && plot[3].areaZ < plot[3].markZ,
    "Profilbalken gruppieren sich hinter umgekehrt gezeichneten Linien bei stabiler Legende")
  try require(
    layers.series[1].points.contains(where: { $0.value < 0 })
      && layers.series[1].colorCode(for: -1, dark: false) == 0x336699
      && !layers.series[1].area,
    "Negativer Zahlungsbalken bleibt einfarbig und ignoriert die Flächenoption")

  let bounded = try render("Client-totals;#336699;DASHDOT;true;1000;true;", isReturn: false)
  try require(
    bounded.series.first?.width == DashboardProfileStyle.maximumLineWidth
      && bounded.warnings.contains { $0.contains("Linienbreite für die Anzeige begrenzt") },
    "Überbreiter Originalstil wird begrenzt und weist sichtbar darauf hin")
  let withoutStroke = try render("Client-totals;#336699;NONE;true;2;true", isReturn: false)
  let withStroke = try render("Client-totals;#336699;SOLID;true;2;true", isReturn: false)
  try require(
    withoutStroke.series.first?.points.map(\.value) == withStroke.series.first?.points.map(\.value)
      && withoutStroke.series.first?.drawsMarks == false && withStroke.series.first?.drawsMarks == true,
    "NONE bewahrt die Werte für die Achse ohne Linie oder Fläche")
}

try checkChartProfileStyles()

@MainActor func checkDashboardClientSeriesAgainstOriginal() throws {
  struct Golden: Decodable {
    struct Case: Decodable {
      struct Run: Decodable {
        let offsets: [Int]
        let minorUnits: [String]
      }
      let id: String
      let input: String
      let rates: String?
      let scope: String
      let entityId: String?
      let fromDate: String
      let endDate: String
      let firstDate: String
      let pointCount: Int
      let series: [String: Run]
    }
    let cases: [Case]
  }

  let reference = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: URL(fileURLWithPath: "reference/dashboard-client-series.pp-0.90.0.json")))
  let names = DashboardClientSeries.allCases.filter { $0 != .dailyReturn }.map {
    $0.rawValue.uppercased()
  }
  let bars: Set<String> = [
    "TRANSFERALS", "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "EARNINGS", "FEES", "TAXES",
  ]
  try require(reference.cases.count == 7, "Sieben Original-Varianten für das Vermögensdiagramm")
  for sample in reference.cases {
    let interval = DashboardInterval(start: sample.fromDate, end: sample.endDate)
    var configuration = ["CLIENT_DATA_SERIES": names.joined(separator: ",")]
    switch (sample.scope, sample.entityId) {
    case ("client", nil): break
    case ("account", .some(let id)): configuration["DATA_SERIES"] = "Account" + id
    case ("portfolio", .some(let id)): configuration["DATA_SERIES"] = "Portfolio" + id
    case ("portfolioWithAccount", .some(let id)): configuration["DATA_SERIES"] = "[+]Portfolio" + id
    default: throw CheckFailure(description: "Unbekannter Originalbereich \(sample.id)")
    }
    var document = try parsePortfolioXML(
      String(contentsOfFile: "reference/" + sample.input, encoding: .utf8))
    if let rates = sample.rates {
      document.exchangeRates = try parseECBRates(
        Data(contentsOf: URL(fileURLWithPath: "reference/" + rates)))
    }
    var cache = DashboardReportCache(document: document, costMethod: "fifo")
    let result = cache.evaluate(
      DashboardWidget(type: "CLIENT_DATA_SERIES_CHART", configuration: configuration),
      kind: .clientSeriesChart, interval: interval)
    guard case .chart(let chart, isReturn: false) = result.report,
      let first = WorkbenchFormat.day(sample.firstDate),
      Set(sample.series.keys) == Set(names), chart.series.map({ $0.id.uppercased() }) == names
    else { throw CheckFailure(description: "Originalreihen fehlen in \(sample.id)") }
    let dates = (0..<sample.pointCount).compactMap { offset in
      WorkbenchFormat.calendar.date(byAdding: .day, value: offset, to: first).map(WorkbenchFormat.iso)
    }
    for (name, actual) in zip(names, chart.series) {
      guard let expected = sample.series[name],
        expected.offsets.count == expected.minorUnits.count && expected.offsets.first == 0,
        expected.offsets.last.map({ $0 < dates.count }) == true,
        zip(expected.offsets, expected.offsets.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
        actual.points.count == dates.count
      else { throw CheckFailure(description: "Ungültige Tagesreihe \(sample.id)/\(name)") }
      var run = 0
      for (offset, point) in actual.points.enumerated() {
        if expected.offsets.indices.contains(run + 1), expected.offsets[run + 1] == offset {
          run += 1
        }
        guard let minorUnits = Double(expected.minorUnits[run]), point.id == dates[offset],
          abs(point.value * 100 - minorUnits) <= 1e-7
        else {
          throw CheckFailure(
            description: "PP-Differenz \(sample.id)/\(name)/\(dates[offset]) bei \(point.value)")
        }
      }
      try require(actual.bar == bars.contains(name), "PP-Tagesreihe \(sample.id)/\(name)")
    }

    if sample.id == "client-full" {
      let xml = """
        <client><version>70</version><settings><configurationSets>
        <entry><string>StatementOfAssetsHistoryView-PICKER</string><config-set><configurations>
        <config><uuid>interest-profile</uuid><name>Zinsen</name>
        <data>Client-interest,Client-interest_accumulated,Client-interest_charge,Client-earnings</data>
        </config></configurations></config-set></entry>
        </configurationSets></settings></client>
        """
      document.chartProfiles = try parsePortfolioXML(xml).chartProfiles
      var profileCache = DashboardReportCache(document: document, costMethod: "fifo")
      let profile = profileCache.evaluate(
        DashboardWidget(type: "ASSET_CHART", configuration: ["CONFIG_UUID": "interest-profile"]),
        kind: .assetChart, interval: interval)
      guard case .chart(let assetChart, isReturn: false) = profile.report else {
        throw CheckFailure(description: "Importiertes Zinsprofil fehlt")
      }
      let values = assetChart.series.compactMap { series in
        series.points.first(where: { $0.id == "2025-06-04" })?.value
      }
      try require(
        assetChart.series.map(\.id)
          == ["Client-interest", "Client-interest_accumulated", "Client-interest_charge", "Client-earnings"]
          && values == [-1, 2, 1, -1],
        "Importiertes Anlageprofil zeigt Zinsbelastung, Nettosumme und Ertrag mit Originalvorzeichen")
    }
  }
}

try checkDashboardClientSeriesAgainstOriginal()

@MainActor func checkDashboardClientSeriesSelection() throws {
  struct OriginalSelection: Decodable {
    struct Widget: Decodable {
      let label: String
      let hasSelection: Bool
      let stored: String?
      let loaded: [String]
    }
    let options: [String]
    let widgets: [Widget]
  }
  let originalSelection = try JSONDecoder().decode(
    OriginalSelection.self,
    from: Data(contentsOf: URL(fileURLWithPath: "reference/dashboard-series-selection.pp-0.90.0.json"))
  )
  let expectedNames = originalSelection.options
  let options = DashboardClientSeriesSelection.options
  let key = DashboardClientSeriesSelection.key
  let defaults: [DashboardClientSeries] = [.totals, .investedCapital, .delta]
  try require(
    expectedNames.count == 19 && options.map(\.configurationName) == expectedNames
      && Set(options.map(\.selectionLabel)).count == expectedNames.count,
    "Die 19 Diagrammoptionen folgen der Originalreihenfolge und sind eindeutig beschriftet")
  let interval = DashboardInterval(start: "2024-12-31", end: "2025-06-30")
  let source = try String(contentsOfFile: "reference/dashboard-reorder.xml", encoding: .utf8)
  let chartSource = source
    .replacingOccurrences(of: "type=\"TOTAL_SUM\"", with: "type=\"CLIENT_DATA_SERIES_CHART\"")
    .replacingOccurrences(
      of: "<string>PERIOD</string><string>1Y</string>",
      with: "<string>REPORTING_PERIOD</string><string>L1Y0</string>")
  var document = try parsePortfolioXML(chartSource)
  let original = document.dashboards[0]
  let originalWidget = original.columns[0].widgets[0]
  let ledger = try parsePortfolioXML(
    String(contentsOfFile: "reference/payments-charges.xml", encoding: .utf8))
  var cache = DashboardReportCache(document: ledger, costMethod: "fifo")
  func rendered(_ widget: DashboardWidget) throws -> DashboardChartOutput {
    let result = cache.evaluate(widget, kind: .clientSeriesChart, interval: interval)
    if case .unavailable(let reason) = result.report { throw CheckFailure(description: reason) }
    guard case .chart(let chart, isReturn: false) = result.report else {
      throw CheckFailure(description: "Konfigurierte Reihe erreicht den Dashboard-Renderer nicht")
    }
    return chart
  }
  var draft = original
  var chosen = originalWidget
  try require(
    originalWidget.sourcePath != nil
      && DashboardClientSeriesSelection(chosen.configuration[key]).editorSeries == defaults,
    "Ein importiertes Widget ohne Auswahl beginnt mit den drei Standardreihen")
  for option in defaults {
    DashboardClientSeriesSelection.set(option, enabled: false, in: &chosen)
  }
  let empty = DashboardClientSeriesSelection(chosen.configuration[key])
  let emptyChart = try rendered(chosen)
  try require(
    empty.code == "" && empty.editorSeries.isEmpty
      && emptyChart.series.map(\.id) == defaults.map(\.rawValue),
    "Letzte Abwahl schreibt explizit leer, der neu aufgebaute Renderer verwendet den Standard")
  var emptyWidget = original.columns[0].widgets[1]
  for option in defaults {
    DashboardClientSeriesSelection.set(option, enabled: false, in: &emptyWidget)
  }
  for option in options.reversed() {
    DashboardClientSeriesSelection.set(option, enabled: true, in: &chosen)
  }
  try require(
    chosen.configuration[key] == expectedNames.joined(separator: ","),
    "Auswahl unabhängig von der Klickreihenfolge in originaler EnumSet-Reihenfolge gespeichert")
  DashboardClientSeriesSelection.set(.dailyReturn, enabled: true, in: &chosen)
  let allChart = try rendered(chosen)
  try require(
    allChart.series.map(\.id) == options.map(\.rawValue)
      && allChart.series.map(\.label) == options.map(\.selectionLabel),
    "Alle gespeicherten Optionen erreichen den tatsächlichen Renderer, ohne Tagesrendite")
  for option in options where ![.dividends, .accumulatedDividends, .fees].contains(option) {
    DashboardClientSeriesSelection.set(option, enabled: false, in: &chosen)
  }
  let selectedChart = try rendered(chosen)
  try require(
    selectedChart.series.map(\.id) == ["dividends", "dividends_accumulated", "fees"]
      && selectedChart.series[0].points.first(where: { $0.id == "2025-06-01" })?.value == 12.34
      && selectedChart.series[2].points.first(where: { $0.id == "2025-06-02" })?.value == 1.23,
    "Teilmenge erreicht echte Dividenden- und Gebührenwerte mit getrennten Kurven")
  try require(
    chosen.sourcePath == originalWidget.sourcePath
      && chosen.configuration.filter { $0.key != key } == originalWidget.configuration,
    "Die Auswahl verändert ausschließlich CLIENT_DATA_SERIES")
  var reset = DashboardWidget(
    type: chosen.type, label: "Reset", configuration: [key: "", "HEIGHT": "BIGGER"])
  DashboardClientSeriesSelection.reset(in: &reset)
  let resetChart = try rendered(reset)
  try require(
    reset.configuration == ["HEIGHT": "BIGGER"]
      && resetChart.series.map(\.id) == defaults.map(\.rawValue),
    "Zurücksetzen entfernt ausschließlich die eigene Einstellung und stellt den Standard wieder her")
  var mixed = original.columns[1].widgets[0]
  mixed.configuration[key] = "FEES,TOTALS,FEES,FUTURE_SERIES,TAXES"
  let untouched = mixed
  DashboardClientSeriesSelection.set(.interest, enabled: true, in: &mixed)
  DashboardClientSeriesSelection.reset(in: &mixed)
  let mixedChart = try rendered(mixed)
  try require(
    mixed == untouched && mixedChart.series.map(\.id) == ["totals", "fees"]
      && !mixedChart.warnings.isEmpty,
    "Unbekannter Eintrag bleibt unverändert und stoppt das Laden wie im Original")
  let unsupported = DashboardClientSeriesSelection("DELTA_PERCENTAGE,DIVIDENDS")
  let importedOrder = DashboardClientSeriesSelection("TAXES,TOTALS,TAXES,")
  try require(
    !unsupported.isEditable && unsupported.chartSeries == defaults
      && importedOrder.isEditable && importedOrder.chartSeries == [.totals, .taxes],
    "Unbekannter erster Wert führt zum Standard, gültige EnumSet-Werte werden sortiert")

  draft.columns[0].widgets[0] = chosen
  draft.columns[0].widgets[1] = emptyWidget
  draft.columns[1].widgets[0] = mixed
  draft.columns[1].widgets.append(reset)
  try updateDashboardDraft(draft, original: original, in: &document)
  let xml = try exportPortfolioXML(document)
  let reread = try parsePortfolioXML(xml)
  let widgets = reread.dashboards[0].columns.flatMap(\.widgets)
  try require(
    widgets.map { $0.configuration[key] } == [
      "DIVIDENDS,DIVIDENDS_ACCUMULATED,FEES", "", mixed.configuration[key], nil,
    ]
      && widgets[0].configuration["REPORTING_PERIOD"] == "L1Y0"
      && widgets[3].configuration["HEIGHT"] == "BIGGER",
    "XML-Rundlauf bewahrt kanonische Auswahl, explizite Leere, unbekannte Werte und Reset")
  try require(
    widgets[0].sourcePath == originalWidget.sourcePath
      && xml.contains("<unknownData marker=\"A\">alpha</unknownData>")
      && xml.contains("extension=\"keep-config\"") && xml.contains("reference=\"../unknownData[1]\""),
    "Originalknoten, fremde Konfiguration und XML-Verweis bleiben erhalten")
  let xmlChart = try rendered(widgets[0])
  try require(
    xmlChart.series.map(\.id) == selectedChart.series.map(\.id),
    "Nach erneutem XML-Import wird dieselbe Teilmenge gerendert")
  try require(widgets.count == originalSelection.widgets.count, "Vier PP-Originalfälle im XML-Export")
  for (widget, sample) in zip(widgets, originalSelection.widgets) {
    let chart = try rendered(widget)
    try require(
      widget.label == sample.label && widget.configuration[key] == sample.stored
        && (widget.configuration[key] != nil) == sample.hasSelection
        && chart.series.map { $0.id.uppercased() } == sample.loaded,
      "XML-Konfiguration und ausgewählte Diagrammreihen stimmen mit PP AspectConfig überein")
  }
  if let path = ProcessInfo.processInfo.environment["PP_DASHBOARD_SELECTION_XML_OUTPUT"] {
    // The preservation fixture contains future XML fields that PP 0.90.0 rejects.
    // Reuse the exact typed editor output in a second, schema-compatible export.
    var compatible = ledger
    let columns = draft.columns.map { column in
      DashboardColumn(
        weight: column.weight,
        widgets: column.widgets.map { widget in
          DashboardWidget(type: widget.type, label: widget.label, configuration: widget.configuration)
        })
    }
    let dashboard = Dashboard(id: draft.id, name: draft.name, columns: columns)
    try updateDashboardDraft(dashboard, original: nil, in: &compatible)
    try exportPortfolioXML(compatible).write(toFile: path, atomically: true, encoding: .utf8)
  }
}

try checkDashboardClientSeriesSelection()

@MainActor func checkDashboardOpeningPayments() throws {
  struct Golden: Decodable {
    struct Sample: Decodable {
      let dates: [String]
      let series: [String: [Int]]
      let start: String
      let scope: String
    }
    let cases: [Sample]
  }
  let original = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: URL(fileURLWithPath: "reference/dashboard-opening-series.pp-0.90.0.json")))
  try require(original.cases.count == 6, "Sechs PP-Originalfälle für Zahlungswerte am Intervallbeginn")
  let names = DashboardClientSeries.allCases.filter { $0 != .dailyReturn }.map { $0.rawValue }
  let widget = DashboardWidget(
    type: "CLIENT_DATA_SERIES_CHART",
    configuration: ["CLIENT_DATA_SERIES": names.map { $0.uppercased() }.joined(separator: ",")])

  func compare(
    _ output: DashboardReportResult, sample: Golden.Sample, prefix: String, label: String
  ) throws {
    guard case .chart(let chart, isReturn: false) = output.report else {
      throw CheckFailure(description: "Starttagdiagramm fehlt \(label)")
    }
    try require(chart.series.map(\.id) == names.map { prefix + $0 }, "PP-Reihen \(label)")
    for (name, line) in zip(names, chart.series) {
      guard let expected = sample.series[name.uppercased()] else {
        throw CheckFailure(description: "Originalreihe \(name) fehlt")
      }
      try require(
        line.points.map(\.id) == sample.dates
          && expected.count == sample.dates.count
          && zip(line.points, expected).allSatisfy { abs($0.0.value * 100 - Double($0.1)) <= 1e-7 },
        "PP-Tagespunkte \(label)/\(name)")
    }
  }

  for sample in original.cases {
    let isFX = sample.scope == "fx"
    let filename = isFX ? "payment-fx-gross.xml" : "payments-charges.xml"
    var document = try parsePortfolioXML(
      String(contentsOfFile: "reference/" + filename, encoding: .utf8))
    if isFX {
      document.exchangeRates = try parseECBRates(
        Data(contentsOf: URL(fileURLWithPath: "reference/payment-rates.xml")))
    }
    guard let end = sample.dates.last else {
      throw CheckFailure(description: "Originalzeitraum fehlt")
    }
    let interval = DashboardInterval(start: sample.start, end: end)
    let scope: PortfolioReportScope
    var scopedWidget = widget
    switch sample.scope {
    case "account":
      let id = "22222222-2222-4222-8222-222222222222"
      scope = .account(id)
      scopedWidget.configuration["DATA_SERIES"] = "Account" + id
    case "portfolio":
      let id = "33333333-3333-4333-8333-333333333333"
      scope = .portfolio(id, includeReferenceAccount: false)
      scopedWidget.configuration["DATA_SERIES"] = "Portfolio" + id
    default:
      scope = .client
    }
    let label = "\(sample.scope)/\(sample.start)"
    let xml = """
      <client><version>70</version><settings><configurationSets>
      <entry><string>StatementOfAssetsHistoryView-PICKER</string><config-set><configurations>
      <config><uuid>payments</uuid><name>Zahlungen</name>
      <data>\(names.map { "Client-" + $0 }.joined(separator: ","))</data></config>
      <config><uuid>totals</uuid><name>Vermögen</name><data>Client-totals</data></config>
      </configurations></config-set></entry>
      </configurationSets></settings></client>
      """
    document.chartProfiles = try parsePortfolioXML(xml).chartProfiles
    var cache = DashboardReportCache(document: document, costMethod: "fifo")
    let chart = cache.evaluate(scopedWidget, kind: .clientSeriesChart, interval: interval)
    try compare(chart, sample: sample, prefix: "", label: label)

    let scopedDocument = try materializePortfolioReport(document, scope: scope)
    var materialized = DashboardReportCache(
      document: scopedDocument, costMethod: "fifo", original: document, reportScope: scope)
    let snapshot = try materialized.snapshot(.client, interval: interval)
    let profile = materialized.evaluate(
      DashboardWidget(type: "ASSET_CHART", configuration: ["CONFIG_UUID": "payments"]),
      kind: .assetChart, interval: interval)
    try compare(profile, sample: sample, prefix: "Client-", label: label + "/Profil")
    let returnChart = materialized.evaluate(
      DashboardWidget(type: "CHART"), kind: .returnChart, interval: interval)
    let after = try materialized.snapshot(.client, interval: interval)
    guard case .chart(let returns, isReturn: true) = returnChart.report else {
      throw CheckFailure(description: "Renditechart fehlt \(label)")
    }
    try require(
      snapshot.timeline == after.timeline && after.timeline.first?.inbound == 0
        && returns.series.first?.points.first?.value == snapshot.timeline.first?.returnPercent,
      "Renditeanker und gemeinsamer Berichtssnapshot bleiben vom Zahlungsdiagramm getrennt \(label)")
  }

  let euro = Account(id: "opening-eur", name: "EUR", currency: "EUR")
  let dollar = Account(id: "opening-usd", name: "USD", currency: "USD")
  let start = "2025-06-04"
  let end = "2025-06-05"
  let missingFX = PortfolioDocument(
    accounts: [euro, dollar],
    transactions: [
      Transaction(
        id: "opening-usd-in", ownerType: "account", ownerId: dollar.id, type: "DEPOSIT",
        date: start, amount: "10", currency: "USD", shares: "0"),
      Transaction(
        id: "opening-usd-out", ownerType: "account", ownerId: dollar.id, type: "REMOVAL",
        date: start, amount: "10", currency: "USD", shares: "0"),
      Transaction(
        id: "opening-eur-in", ownerType: "account", ownerId: euro.id, type: "DEPOSIT",
        date: end, amount: "5", currency: "EUR", shares: "0"),
    ])
  var missing = DashboardReportCache(document: missingFX, costMethod: "fifo")
  let range = DashboardInterval(start: start, end: end)
  let output = missing.evaluate(widget, kind: .clientSeriesChart, interval: range)
  guard case .chart(let incomplete, isReturn: false) = output.report else {
    throw CheckFailure(description: "Diagramm mit fehlendem Starttag-FX fehlt")
  }
  let transfers = incomplete.series.first { $0.id == "transferals" }
  let accumulated = incomplete.series.first { $0.id == "transferals_accumulated" }
  try require(
    transfers?.points.map(\.id) == [end] && transfers?.points.first?.value == 5
      && accumulated?.points.isEmpty == true
      && incomplete.warnings.contains { $0.contains("Wechselkurse") },
    "Fehlender Starttagkurs bleibt sichtbar und eine kumulierte Reihe beginnt nicht mit Teilwerten")

  let group = PortfolioGroup(
    id: "opening-group", name: "Halbes Konto", portfolioIds: [], accountIds: [euro.id],
    weights: [euro.id: 5000])
  let groupScope = PortfolioReportScope.group(group)
  let groupDocument = try materializePortfolioReport(missingFX, scope: groupScope)
  var weighted = DashboardReportCache(
    document: groupDocument, costMethod: "fifo", original: missingFX, reportScope: groupScope)
  let groupResult = weighted.evaluate(
    widget, kind: .clientSeriesChart, interval: DashboardInterval(start: end, end: end))
  guard case .chart(let groupChart, isReturn: false) = groupResult.report else {
    throw CheckFailure(description: "Gewichtetes Starttagdiagramm fehlt")
  }
  try require(
    groupChart.series.first { $0.id == "transferals" }?.points.first?.value == 2.5
      && groupChart.series.first { $0.id == "transferals_accumulated" }?.points.first?.value == 2.5,
    "Starttagzufluss nutzt das bereits gewichtete Dokument genau einmal")
}

try checkDashboardOpeningPayments()

let csv = parsePriceCSV("Datum;Kurs\r\n2025-01-01;100,12345678\r\n2025-01-03;121,25\r\n")
try require(csv.errors.isEmpty && csv.prices.count == 2, "Kursdatei einlesen")
var edited = security
edited.latest = Price(date: "2025-01-03", value: "119")
edited.latestDetails = LatestQuoteDetails(high: "121", low: "117.01", volume: "0")
applyPriceCSV(csv.prices, to: &edited)
try require(
  edited.latest?.value == "119"
    && edited.latestDetails?.volume == "0"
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
  target: .latest, originalDetails: edited.latestDetails, to: &latestEdit)
try require(
  latestEdit.latest?.value == "119.87654321" && latestEdit.prices == edited.prices
    && latestEdit.latestDetails == edited.latestDetails,
  "Letzten Kurs getrennt am selben Datum bearbeiten")
try applyManualPrice(
  nil, original: latestEdit.latest, target: .latest,
  originalDetails: latestEdit.latestDetails, to: &latestEdit)
try require(
  latestEdit.latest == nil && latestEdit.latestDetails == nil && latestEdit.prices == edited.prices,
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
let outdatedDetails: Void? = try? applyManualPrice(
  nil, original: originalLatest, target: .latest,
  originalDetails: LatestQuoteDetails(high: "120"), to: &conflicting)
try require(
  outdatedConfirmation == nil && outdatedLatest == nil && outdatedDetails == nil
    && conflicting.prices == [replacement] && conflicting.latest == originalLatest
    && conflicting.latestDetails == edited.latestDetails,
  "Zwischenzeitlich aktualisierte Kurse bleiben erhalten")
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
  "Separater letzter Kurs speichert eigene PP-Felder und lässt Historienkonfiguration erhalten")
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
  "Pfadänderungen bewahren die originalen Exponentialfaktoren für Historie und letzten Kurs")
historicalJSON["GENERIC-JSON-FACTOR"] = "0,125"
editedLatestJSON.json["FACTOR"] = ""
try HistoricalJSONQuoteDraft.apply(historicalJSON, to: &importedJSON, original: beforeJSON)
try editedLatestJSON.apply(to: &importedJSON, original: beforeJSON)
try require(
  importedJSON.feedProperties?["GENERIC-JSON-FACTOR"] == "0.125"
    && importedJSON.feedProperties?["GENERIC-JSON-FACTOR-LATEST"] == nil,
  "Bewusst geänderte Faktoren werden validiert oder beim Leeren entfernt")
var inheritedFeed = separateFeed
var inheritedDraft = LatestQuoteDraft(separateFeed)
inheritedDraft.feed = ""
try inheritedDraft.apply(to: &inheritedFeed, original: separateFeed)
try require(
  inheritedFeed.latestFeed == nil && inheritedDraft.effectiveFeed(historical: "YAHOO") == "YAHOO"
    && inheritedFeed.feedProperties?["ORIGINAL-FIELD"] == "behalten",
  "Übernahme der historischen Kursquelle bewahrt Zusatzmetadaten")
var invalidFeed = historicFeed
latestDraft.url = "http://example.test/quote"
let invalidLatest: Void? = try? latestDraft.apply(to: &invalidFeed, original: historicFeed)
try require(
  invalidLatest == nil && invalidFeed == historicFeed,
  "Ungültige separate Kursquelle verändert Stammdaten nicht")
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
  "Optionale Quandl-Spalte lässt sich leeren, ungültiger Datensatz überschreibt nichts")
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
if case .investmentHeatmap(let years, let currency, let showsAverage) = investments.report {
  try require(
    years.first?.months.first == 9500 && currency == "EUR" && !showsAverage,
    "Bruttoinvestition zieht Kaufgebühren ab")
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
  "Gruppenanteile haben Cent-Prozent-Präzision und entfernen abgewählte Mitglieder")
for invalid in ["0", "100,01", "0,001", ""] {
  weightDraft[.account("account")] = invalid
  var invalidGroup = draftGroup
  let result = Result { try weightDraft.apply(to: &invalidGroup, in: weightDocument) }
  if case .failure = result {
    try require(true, "Gruppenanteil \(invalid.debugDescription) wird abgewiesen")
  } else {
    throw CheckFailure(
      description: "Ungültiger Gruppenanteil \(invalid.debugDescription) übernommen")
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
  let xmlURL = URL(fileURLWithPath: "reference/\(fixture).xml")
  let goldenURL = URL(fileURLWithPath: "reference/\(caseName).pp-0.90.0.json")
  let golden = try JSONDecoder().decode(WeightedGroupOracle.self, from: Data(contentsOf: goldenURL))
  var document = try parsePortfolioXML(String(contentsOf: xmlURL, encoding: .utf8))
  let input = golden.provenance.options
  let expectedWeights = try Dictionary(
    uniqueKeysWithValues: input.weights.split(separator: ",").map { token in
      let fields = token.split(separator: ":")
      guard fields.count == 2, let weight = Int(fields[1]) else {
        throw CheckFailure(description: "Ungültiges PP-Gruppengewicht")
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
    "Gewichteter Gruppenwert und Kontensalden entsprechen Original-PP (\(caseName))")
  if !hasFX, let irr = Double(golden.performance.irr), let twr = Double(golden.performance.twr) {
    try require(
      approximate(result.irr, irr * 100) && approximate(result.twr, twr * 100),
      "Gewichtete Gruppenrenditen entsprechen Original-PP (\(caseName))")
  }
}

func writeTextPDF(_ text: String, to url: URL) throws {
  var mediaBox = CGRect(x: 0, y: 0, width: 1400, height: 900)
  guard let consumer = CGDataConsumer(url: url as CFURL),
    let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
  else { throw CheckFailure(description: "PDF-Testdatei konnte nicht erzeugt werden.") }
  let font = CTFontCreateWithName("Menlo" as CFString, 10, nil)
  let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
  let lines = text.components(separatedBy: .newlines)
  for start in stride(from: 0, to: lines.count, by: 28) {
    context.beginPDFPage(nil)
    for (offset, line) in lines[start..<min(start + 28, lines.count)].enumerated() {
      context.textPosition = CGPoint(x: 30, y: 840 - offset * 15)
      CTLineDraw(
        CTLineCreateWithAttributedString(
          NSAttributedString(string: line, attributes: [fontKey: font])),
        context)
    }
    context.endPDFPage()
  }
  context.closePDF()
}

@MainActor func checkPDFImportReview() throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let first = directory.appendingPathComponent("Kauf.pdf")
  let invalid = directory.appendingPathComponent("Fehler.pdf")
  let repeated = directory.appendingPathComponent("Kopie.pdf")
  let text = try String(
    contentsOfFile: "reference/importers/baaderbank-Kauf01.txt", encoding: .utf8)
  try writeTextPDF(text, to: first)
  try "beschädigtes PDF".write(to: invalid, atomically: true, encoding: .utf8)
  try FileManager.default.copyItem(at: first, to: repeated)
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  let batch = try PDFImportLoader.load([first, invalid, repeated], context: context)
  try require(
    batch.files.map(\.filename) == ["Kauf.pdf", "Fehler.pdf", "Kopie.pdf"]
      && batch.files[0].preview.transactions.count == 2
      && batch.files[1].preview.errors.count == 1
      && batch.files[2].preview.transactions.count == 2,
    "PDFKit liest mehrseitige Kaufbelege und ordnet defekte Dateien einzeln zu")
  let firstID = batch.files[0].id
  let invalidID = batch.files[1].id
  let repeatedID = batch.files[2].id
  func duplicates(_ preview: ImportPreview) -> Set<String> {
    preview.transactions.count > 2 ? Set(preview.transactions.suffix(2).map(\.id)) : []
  }
  let initial = PDFImportReview(
    batch, including: [firstID, invalidID, repeatedID], findDuplicates: duplicates)
  try require(
    !initial.canImport && initial.count == 2,
    "Ein ausgewählter PDF-Dateifehler blockiert den Gesamtimport")
  var review = PDFImportReview(batch, including: [firstID, repeatedID], findDuplicates: duplicates)
  try require(
    review.canImport && review.count == 2 && review.selection.preview.securities.count == 1
      && Set(review.selection.transactionFileIds.values) == [firstID, repeatedID],
    "Dateiausschluss erhält Buchungspaare, Quelldateien und gemeinsame Wertpapier-ID")
  let duplicate = review.selection.preview.transactions[2]
  review.setDuplicate(duplicate.id, included: true)
  try require(
    review.count == 4 && review.includedDuplicates.count == 2,
    "Dublettenfreigabe aktiviert beide Beine des PDF-Buchungspaars")
  review.setDuplicate(duplicate.id, included: false)
  try require(
    review.count == 2 && review.includedDuplicates.isEmpty,
    "Dublettenabwahl deaktiviert beide Beine des PDF-Buchungspaars")
  review = PDFImportReview(batch, including: [repeatedID], findDuplicates: duplicates)
  try require(
    review.canImport && review.count == 2 && review.duplicates.isEmpty
      && review.selection.preview.securities.first?.isin == "IE0032895942"
      && review.selection.preview.transactions.allSatisfy { $0.amount == "208.95" },
    "Geänderte Dateiauswahl berechnet Dubletten neu und bewahrt den Kauf aus der verbleibenden Datei"
  )
  try require(
    !PDFImportReview(batch, including: [], findDuplicates: duplicates).canImport,
    "Leere PDF-Auswahl kann nicht übernommen werden")
  let oversized = Result {
    try PDFImportLoader.load(
      Array(repeating: first, count: PDFImportLoader.maxFiles + 1), context: context)
  }
  if case .failure = oversized {
    try require(true, "PDF-Dateilimit blockiert den Lesevorgang")
  } else {
    throw CheckFailure(description: "PDF-Dateilimit wurde ignoriert")
  }
}

try checkPDFImportReview()

let commerzSources = try ["Dividende08", "SteuerbehandlungVonDividende08"].map { name in
  PDFImportInput(
    id: name, filename: name + ".pdf",
    text: try String(
      contentsOfFile: "reference/importers/commerzbank-\(name).txt", encoding: .utf8))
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
  "Zusammengeführter PDF-Eintrag zeigt beide Quelldateien in Auswahlreihenfolge")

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
  throw CheckFailure(description: "Anteilige Zinsbuchung fehlt")
}
try require(
  incomeRows.count == 1 && weightedInterest.amount == "5"
    && originalReportBooking(weightedInterest, in: scopeDocument) == originalInterest,
  "Gruppenbericht zeigt anteilige Buchung und löst zum Bearbeiten den vollen Originalbetrag auf")
let groupOptions = reportOptionsWithStart(groupContext)
try require(
  groupOptions.from == "2025-04-30" && groupOptions.date == "2025-07-01",
  "Gesamtzeitraum beginnt im gewählten Bereich und ignoriert fremde Buchungen")
let scopePayments = try calculatePayments(
  groupContext.document, options: groupOptions, mode: .interest, gross: true)
try require(
  scopePayments.entries.map(\.amount) == ["5"]
    && scopePayments.entries.first?.transactionId == originalInterest.id,
  "Zahlungsbericht und Buchungsdrilldown verwenden denselben gewichteten Bereich")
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
  "Dashboard-Summe berücksichtigt die Gruppengewichte ohne Buchungen anderer Konten")
if case .unavailable(let reason) = excludedDashboardAccount.report {
  try require(
    reason.contains("außerhalb des Berichtsbereichs"),
    "Dashboard kennzeichnet ein ausgeschlossenes Konto")
} else {
  throw CheckFailure(description: "Dashboard zeigte ein Konto außerhalb des Berichtsbereichs")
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
  "Mehrfachaktionen verwenden nur sichtbare ausgewählte Wertpapiere")
let retiredCount = try changeSecurityStatus(
  selectedSecurityIds, retired: true, in: &selectionDocument)
try require(
  retiredCount == 1 && selectionDocument.securities.map(\.retired) == [true, true, nil]
    && selectionDocument.transactions == lookupDocument.transactions,
  "Sammelstatus ändert nur abweichende ausgewählte Stammdaten und erhält Buchungen")
let addedCount = try changeWatchlistMembership(
  selectedSecurityIds, watchlistId: "research", adding: true, in: &selectionDocument)
let repeatedCount = try changeWatchlistMembership(
  selectedSecurityIds, watchlistId: "research", adding: true, in: &selectionDocument)
try require(
  addedCount == 2 && repeatedCount == 0
    && selectionDocument.watchlists[0].securityIds == [
      hiddenSecurity.id, searchSecurity.id, otherSecurity.id,
    ],
  "Watchlist ergänzt Auswahl einmalig in stabiler Reihenfolge")
let removedCount = try changeWatchlistMembership(
  selectedSecurityIds, watchlistId: "research", adding: false, in: &selectionDocument)
try require(
  removedCount == 2 && selectionDocument.watchlists[0].securityIds == [hiddenSecurity.id]
    && selectionDocument.securities.count == 3,
  "Watchlist-Sammelentfernung lässt Wertpapiere und fremde Mitgliedschaften bestehen")
let staleSelection = Result {
  try changeSecurityStatus(["missing", searchSecurity.id], retired: false, in: &selectionDocument)
}
if case .failure = staleSelection {
  try require(
    selectionDocument.securities.first?.retired == true, "Veraltete Auswahl mutiert keine Teilmenge"
  )
} else {
  throw CheckFailure(description: "Veraltete Mehrfachauswahl wurde angenommen")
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
  "Direktbuchung übernimmt Wertpapier, Depot oder Verrechnungskonto und Buchungsart")
let historicDelivery = PortfolioCore.Transaction(
  id: "delivery", ownerType: "portfolio", ownerId: firstPortfolio.id, type: "DELIVERY_INBOUND",
  date: "2025-01-03", amount: "150", currency: "USD", shares: "3", securityId: searchSecurity.id)
var securityLedgerDocument = lookupDocument
securityLedgerDocument.transactions.append(historicDelivery)
let securityLedgerRows = securityLedgerBookings(searchSecurity.id, document: securityLedgerDocument)
try require(
  securityLedgerRows == [portfolioTrade, historicDelivery],
  "Wertpapierhistorie zeigt originale Depotbuchung eines verknüpften Kaufs genau einmal")
let securityPositions = try securityLedgerPositions(
  searchSecurity.id, document: securityLedgerDocument, date: "2025-01-04", costMethod: "fifo")
try require(
  Dictionary(
    uniqueKeysWithValues: securityPositions.holdings.compactMap { row in
      row.portfolioId.map { ($0, row.shares) }
    })
    == [firstPortfolio.id: "3", secondPortfolio.id: "1"],
  "Wertpapierbestände werden separat für jedes Originaldepot bewertet")

@MainActor func checkHistoricalSecurityPositions() throws {
  struct OriginalLots: Decodable {
    struct Lot: Decodable {
      let portfolioId: String
      let currency: String
      let net: String
    }
    let date: String
    let baseCurrency: String
    let fifoLots: [Lot]
  }

  let fixture = "reference/transfer-in-before-out-fx"
  var document = try parsePortfolioXML(String(contentsOfFile: fixture + ".xml", encoding: .utf8))
  let original = try JSONDecoder().decode(
    OriginalLots.self, from: Data(contentsOf: URL(fileURLWithPath: fixture + "-lots.pp-0.90.0.json")))
  let securityId = document.securities[0].id
  document.exchangeRates = [
    ExchangeRate(date: "2023-12-29", baseCurrency: "EUR", currency: "USD", rate: "1.2"),
    ExchangeRate(date: original.date, baseCurrency: "EUR", currency: "USD", rate: "2"),
  ]
  let positions = try securityLedgerPositions(
    securityId, document: document, date: original.date, costMethod: "fifo")
  let expected = Dictionary(
    uniqueKeysWithValues: original.fifoLots.filter { $0.currency == original.baseCurrency }.map {
      let amount = NSDecimalNumber(decimal: Decimal(string: $0.net)! / 100).stringValue
      return ($0.portfolioId, WorkbenchFormat.money(amount, $0.currency))
    })
  let actual = Dictionary(
    uniqueKeysWithValues: positions.holdings.compactMap { holding in
      holding.portfolioId.map { ($0, positions.historicalCostText(holding)) }
    })
  try require(
    positions.showsHistoricalCost && positions.reportCurrency == original.baseCurrency
      && actual == expected
      && actual.count == 2 && positions.holdings.allSatisfy { $0.costBasis == "500" },
    "Depotdetail zeigt PP-FIFO-Einstände in EUR neben USD und verwendet den historischen Kurs")

  document.exchangeRates?.removeFirst()
  let unavailable = try securityLedgerPositions(
    securityId, document: document, date: original.date, costMethod: "fifo")
  try require(
    unavailable.showsHistoricalCost && unavailable.holdings.count == 2
      && unavailable.holdings.allSatisfy { unavailable.historicalCostText($0) == "Offen" },
    "Ein Kurs am Stichtag ersetzt keinen fehlenden historischen Kurs im Depotdetail")

  document.baseCurrency = "USD"
  let matching = try securityLedgerPositions(
    securityId, document: document, date: original.date, costMethod: "fifo")
  try require(
    matching.reportCurrency == "USD" && matching.holdings.count == 2
      && !matching.showsHistoricalCost,
    "Depotdetail lässt die zusätzliche Einstandsspalte bei gleicher Währung weg")
}

try checkHistoricalSecurityPositions()

@MainActor func checkLedgerDetailReports() throws {
  let security = Security(
    id: "detail-security", name: "Wertpapier", currency: "USD",
    prices: [Price(date: "2025-01-01", value: "12")])
  let usd = Account(id: "detail-usd", name: "Abrechnung", currency: "USD")
  let eur = Account(id: "detail-eur", name: "Abrechnung", currency: "EUR", retired: true)
  let first = Portfolio(id: "detail-depot", name: "Depot", referenceAccountId: usd.id)
  let second = Portfolio(
    id: "detail-other", name: "Depot", referenceAccountId: eur.id, retired: true)
  let empty = Portfolio(id: "detail-empty", name: "Leeres Depot")
  let transactions = [
    Transaction(
      id: "detail-funding", ownerType: "account", ownerId: usd.id, type: "DEPOSIT",
      date: "2025-01-01", amount: "1000", currency: "USD", shares: "0"),
    Transaction(
      id: "detail-buy-cash", ownerType: "account", ownerId: usd.id, type: "BUY",
      date: "2025-01-02T09:00", amount: "100", currency: "USD", shares: "0", securityId: security.id,
      crossEntryId: "detail-buy"),
    Transaction(
      id: "detail-buy-security", ownerType: "portfolio", ownerId: first.id, type: "BUY",
      date: "2025-01-02T09:00", amount: "100", currency: "USD", shares: "10", securityId: security.id,
      crossEntryId: "detail-buy"),
    Transaction(
      id: "detail-transfer-out", ownerType: "account", ownerId: usd.id, type: "TRANSFER_OUT",
      date: "2025-01-03", amount: "40", currency: "USD", shares: "0", crossEntryId: "detail-transfer"),
    Transaction(
      id: "detail-transfer-in", ownerType: "account", ownerId: eur.id, type: "TRANSFER_IN",
      date: "2025-01-03", amount: "20", currency: "EUR", shares: "0", crossEntryId: "detail-transfer"),
    Transaction(
      id: "detail-other-security", ownerType: "portfolio", ownerId: second.id,
      type: "DELIVERY_INBOUND", date: "2025-01-01", amount: "28", currency: "USD", shares: "2",
      securityId: security.id),
    Transaction(
      id: "detail-future-funding", ownerType: "account", ownerId: usd.id, type: "DEPOSIT",
      date: "2025-01-07", amount: "99", currency: "USD", shares: "0"),
  ]
  var document = PortfolioDocument(
    baseCurrency: "EUR", securities: [security], accounts: [eur, usd],
    portfolios: [first, second, empty], transactions: transactions,
    exchangeRates: [ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "2")])
  let options = OverviewOptions(date: "2025-01-04", from: "2025-01-02")
  let account = try calculateLedgerDetail(.account(usd.id), document: document, options: options)
  try require(
    account.overview.baseCurrency == "USD" && account.overview.balances.map(\.accountId) == [usd.id]
      && account.overview.balances.first?.balance == "860" && account.overview.holdings.isEmpty
      && account.overview.timeline.map(\.date) == ["2025-01-02", "2025-01-03", "2025-01-04"]
      && account.overview.timeline.map(\.value) == [900, 860, 860],
    "Kontodetail berechnet Tagessalden in Kontowährung im gewählten Zeitraum ohne andere Konten")

  let depot = try calculateLedgerDetail(.portfolio(first.id), document: document, options: options)
  try require(
    depot.overview.securitiesValue == "60" && depot.overview.totalValue == "60"
      && depot.overview.balances.isEmpty && depot.overview.holdings.map(\.portfolioId) == [first.id]
      && depot.overview.holdings.map(\.shares) == ["10"]
      && depot.positions.first?.metrics.value == "60"
      && depot.referenceBalance?.accountId == usd.id && depot.referenceBalance?.currency == "USD"
      && depot.referenceBalance?.balance == "860" && document.transactions == transactions,
    "Depotdetail bewertet nur das gewählte Depot und zeigt den unveränderten Verrechnungssaldo getrennt")

  let balances = try calculateLedgerBalances(document: document, date: options.date)
  try require(
    balances.cashValue == "450" && balances.accountBalances == [usd.id: "860", eur.id: "20"]
      && balances.portfolioValues == [first.id: "60", second.id: "12", empty.id: "0"]
      && balances.portfolioTotal == "72",
    "Listenwerte zum Stichtag: FX und beide Summen mit inaktiven Konten und Depots")

  var withoutQuotes = document
  withoutQuotes.securities[0].prices = []
  let fallback = try calculateLedgerBalances(document: withoutQuotes, date: options.date)
  try require(
    fallback.portfolioValues[first.id] == "50" && fallback.portfolioValues[second.id] == "14"
      && fallback.portfolioTotal == "64",
    "Die Depotsumme addiert die getrennten Bewertungen aus den letzten Depotbuchungen")

  document.exchangeRates = []
  let missingFX = try calculateLedgerBalances(document: document, date: options.date)
  try require(
    missingFX.cashValue == nil && missingFX.accountBalances == balances.accountBalances
      && missingFX.portfolioValues == [empty.id: "0"] && missingFX.portfolioTotal == nil,
    "Fehlende Wechselkurse lassen nur betroffene Werte offen")
  let unavailable = try calculateLedgerDetail(
    .portfolio(first.id), document: document, options: options)
  try require(
    unavailable.overview.securitiesValue == nil && unavailable.overview.holdings.first?.value == "120"
      && unavailable.overview.warnings.contains { $0.contains("Wechselkurs USD/EUR") }
      && unavailable.positions.count == 1 && unavailable.positions.first?.metrics.value == nil
      && unavailable.positions.first?.metrics.gain == nil
      && unavailable.referenceBalance?.balance == "860",
    "Fehlender Wechselkurs lässt Depotwert offen und erhält die Werte in Originalwährungen")

  document.portfolios.removeFirst()
  let stale = try? calculateLedgerDetail(.portfolio(first.id), document: document, options: options)
  try require(
    stale == nil && LedgerDetailTarget.account(first.id).resolve(in: document) == nil
      && LedgerDetailTarget.portfolio(second.id).resolve(in: document) != nil,
    "Entferntes Depot fällt trotz gleichem Namen nicht auf ein anderes Objekt zurück")
}

try checkLedgerDetailReports()

@MainActor func checkDepotDetailsAgainstOriginal() throws {
  struct Original: Decodable {
    struct Record: Decodable {
      let shares: String
      let endValue: String
      let fifoCost: String
      let fifoGain: String
      let fifoGainRatio: String
      let movingAverageCost: String
      let movingAverageGain: String
      let movingAverageGainRatio: String
    }
    struct Provenance: Decodable {
      struct Options: Decodable { let portfolio: String }
      let options: Options
    }
    let date: String
    let baseCurrency: String
    let securityPerformance: [Record]
    let provenance: Provenance
  }

  func decimalString(_ scaled: String, divisor: Decimal = 100) -> String {
    NSDecimalNumber(decimal: Decimal(string: scaled)! / divisor).stringValue
  }

  for currency in ["eur", "fx"] {
    let suffix = currency == "fx" ? "-fx" : ""
    var document = try parsePortfolioXML(
      String(
        contentsOfFile: "reference/transfer-in-before-out-next-day\(suffix).xml",
        encoding: .utf8))
    if currency == "fx" {
      document.exchangeRates = try parseECBRates(
        Data(contentsOf: URL(fileURLWithPath: "reference/payment-short-long-fx-rates.xml")))
    }
    for stage in ["before", "after"] {
      for owner in ["source", "destination"] {
        let name = "\(currency)-\(stage)-\(owner)"
        let original = try JSONDecoder().decode(
          Original.self,
          from: Data(
            contentsOf: URL(fileURLWithPath: "reference/transfer-depot-view-\(name).pp-0.90.0.json")))
        let ownerId = original.provenance.options.portfolio
        for method in ["fifo", "movingAverage"] {
          let report = try calculateLedgerDetail(
            .portfolio(ownerId), document: document,
            options: OverviewOptions(date: original.date, costMethod: method))
          guard report.positions.count == 1, let row = report.positions.first,
            let expected = original.securityPerformance.first
          else {
            throw CheckFailure(description: "Position fehlt im Originalvergleich \(name)/\(method)")
          }
          let basis = method == "fifo" ? expected.fifoCost : expected.movingAverageCost
          let gain = method == "fifo" ? expected.fifoGain : expected.movingAverageGain
          let ratio = method == "fifo" ? expected.fifoGainRatio : expected.movingAverageGainRatio
          let percent = Double(ratio)! * 100
          let matchesPercentage =
            percent.isFinite
            ? row.metrics.gainPercent.map { abs($0 - percent) < 1e-9 } == true
            : row.metrics.gainPercent == nil && row.gainPercentText == "—"
              && row.gainPercentHelp?.contains("Einstand von 0") == true
          try require(
            report.overview.baseCurrency == original.baseCurrency
              && report.overview.securitiesValue == decimalString(expected.endValue)
              && row.holding.portfolioId == ownerId
              && row.holding.shares == decimalString(expected.shares, divisor: 100_000_000)
              && row.metrics.value == decimalString(expected.endValue)
              && row.metrics.costBasis == decimalString(basis)
              && row.metrics.gain == decimalString(gain) && matchesPercentage,
            "Depotdetail folgt PP-Bestandswerten nach Übertrag \(name)/\(method)")
          if method == "fifo" {
            let balances = try calculateLedgerBalances(document: document, date: original.date)
            try require(
              balances.portfolioValues[ownerId] == decimalString(expected.endValue),
              "Depotwert in der Liste folgt PP nach Übertrag \(name)")
          }
          if name == "fx-after-source" && method == "fifo" {
            try require(
              row.holding.gain == "0" && row.metrics.gain == "0.01"
                && row.gainPercentText.contains("0,0024000384"),
              "Der EUR-Centgewinn erscheint trotz null USD-Gewinn mit sichtbarem Prozentwert")
          }
        }
      }
    }
  }
}

try checkDepotDetailsAgainstOriginal()

@MainActor func checkContextualBookingImport() throws {
  let account = Account(id: "import-account", name: "Verrechnung", currency: "EUR")
  let otherAccount = Account(id: "import-other-account", name: account.name, currency: "EUR")
  let depot = Portfolio(id: "import-depot", name: "Depot", referenceAccountId: account.id)
  let otherDepot = Portfolio(
    id: "import-other-depot", name: depot.name, referenceAccountId: otherAccount.id)
  let document = PortfolioDocument(
    accounts: [otherAccount, account], portfolios: [otherDepot, depot])
  let project = UUID()
  let accountLaunch = BookingImportLaunch(project: project, target: .account(account.id), format: .csv)
  let depotLaunch = BookingImportLaunch(project: project, target: .portfolio(depot.id), format: .pdf)
  guard let cashTargets = accountLaunch.initialTargets(in: document, project: project),
    let depotTargets = depotLaunch.initialTargets(in: document, project: project)
  else {
    throw CheckFailure(description: "Konten und Depots wurden im Importkontext nicht aufgelöst")
  }
  try require(
    cashTargets == BookingImportTargets(accountId: account.id, portfolioId: nil)
      && depotTargets == BookingImportTargets(accountId: account.id, portfolioId: depot.id)
      && depotLaunch.initialTargets(in: document, project: UUID()) == nil,
    "Importvorauswahl nutzt IDs im geöffneten Projekt auch bei gleichen Konten- und Depotnamen")

  var changed = document
  changed.accounts.removeLast()
  let noReference = depotLaunch.initialTargets(in: changed, project: project)
  try require(
    noReference == BookingImportTargets(accountId: nil, portfolioId: depot.id)
      && accountLaunch.initialTargets(in: changed, project: project) == nil
      && (try? noReference?.context(in: changed)) == nil
      && (try? depotTargets.context(in: changed)) == nil,
    "Fehlendes Verrechnungskonto bleibt offen und gelöschtes Konto sperrt die Vorschau")

  changed = document
  changed.portfolios.removeLast()
  try require(
    depotLaunch.initialTargets(in: changed, project: project) == nil
      && (try? depotTargets.context(in: changed)) == nil,
    "Ein inzwischen gelöschtes Depot wird vor der Vorschau abgewiesen")

  let cash = parseCSV(
    "Datum;Typ;Betrag;Währung\n2025-01-01;DEPOSIT;50,00;EUR",
    context: try cashTargets.context(in: document))
  try require(
    cash.errors.isEmpty && cash.transactions.count == 1
      && cash.transactions.first?.ownerType == "account"
      && cash.transactions.first?.ownerId == account.id,
    "Die CSV-Vorschau bucht eine Einlage für das ausgewählte Konto")

  let input = PDFImportInput(
    id: "postbank-buy", filename: "Kauf02.pdf",
    text: try String(contentsOfFile: "reference/importers/postbank-Kauf02.txt", encoding: .utf8))
  let batch = parsePDFBatch([input], context: try depotTargets.context(in: document))
  let preview = assembleImportBatch(batch, including: [input.id]).preview
  try require(
    preview.errors.isEmpty && preview.transactions.count == 2
      && preview.transactions.first { $0.ownerType == "portfolio" }?.ownerId == depot.id
      && preview.transactions.first { $0.ownerType == "account" }?.ownerId == account.id
      && preview.transactions.first?.crossEntryId != nil
      && preview.transactions.first?.crossEntryId == preview.transactions.last?.crossEntryId
      && document.transactions.isEmpty && document.securities.isEmpty,
    "Die Postbank-Vorschau verbindet das gewählte Depot und Verrechnungskonto ohne Übernahme")

  let foreignAccount = Account(id: "import-usd", name: account.name, currency: "USD")
  var multiCurrency = document
  multiCurrency.accounts.append(foreignAccount)
  let pdfContext = try depotTargets.context(
    in: multiCurrency,
    currencyAccounts: ["USD": foreignAccount.id, "CHF": otherAccount.id, "EUR": account.id],
    pdfTransferAccountId: otherAccount.id)
  try require(
    pdfContext.accountId == account.id && pdfContext.pdfTransferAccount?.id == otherAccount.id
      && pdfContext.currencyAccountIds == ["USD": foreignAccount.id],
    "PDF-Verrechnung nach Währung und gleichwähriges Gegenkonto bleiben getrennt")
  try require(
    (try? depotTargets.context(in: multiCurrency, pdfTransferAccountId: foreignAccount.id)) == nil
      && (try? depotTargets.context(in: multiCurrency, pdfTransferAccountId: account.id)) == nil,
    "Ein falschwähriges oder identisches PDF-Gegenkonto wird abgewiesen")

  let foreignInput = PDFImportInput(
    id: "ebase-foreign", filename: "Umsatzabrechnung04.pdf",
    text: try String(contentsOfFile: "reference/ebase/Umsatzabrechnung04.txt", encoding: .utf8))
  let foreignBatch = parsePDFBatch([foreignInput], context: pdfContext)
  let foreignPreview = assembleImportBatch(foreignBatch, including: [foreignInput.id]).preview
  let foreignPayments = foreignPreview.transactions.filter { $0.ownerType == "account" }
  try require(
    foreignPreview.errors.isEmpty && !foreignPayments.isEmpty
      && foreignPayments.allSatisfy { $0.currency == "USD" && $0.ownerId == foreignAccount.id },
    "Die ebase-PDF-Vorschau verwendet das ausdrücklich zugeordnete USD-Konto")
}

try checkContextualBookingImport()

@MainActor func checkBookingImportLabels() throws {
  let sharedId = "konto-123456"
  let otherId = "zweites-123456"
  let accounts = [
    Account(id: sharedId, name: "Abrechnung", currency: "EUR"),
    Account(id: otherId, name: "Abrechnung", currency: "EUR"),
    Account(id: "usd", name: "Abrechnung", currency: "USD"),
  ]
  let portfolios = [
    Portfolio(id: sharedId, name: "Depot"),
    Portfolio(id: otherId, name: "Depot"),
    Portfolio(id: "similar", name: "Depot · ID 123456"),
    Portfolio(id: "empty", name: BookingImportLabels.noPortfolio),
  ]
  let security = Security(id: sharedId, name: "Wertpapier", currency: "EUR")
  let document = PortfolioDocument(securities: [security], accounts: accounts, portfolios: portfolios)
  let labels = BookingImportLabels(document)
  try require(
    Set(accounts.map { labels.account($0.id) }).count == accounts.count
      && labels.account(sharedId).hasPrefix("Abrechnung · EUR · ID ")
      && labels.account(otherId).hasPrefix("Abrechnung · EUR · ID ")
      && labels.account("usd") == "Abrechnung · USD",
    "Gleichnamige Konten gleicher Währung mit gleichem ID-Ende bleiben eindeutig")
  try require(
    Set(portfolios.map { labels.portfolio($0.id) }).count == portfolios.count
      && labels.portfolio("similar") == portfolios[2].name
      && labels.portfolio("empty") != BookingImportLabels.noPortfolio,
    "Depotbeschriftungen kollidieren weder mit anderen Anzeigenamen noch mit der leeren Auswahl")
  let reordered = BookingImportLabels(
    PortfolioDocument(accounts: Array(accounts.reversed()), portfolios: Array(portfolios.reversed())))
  try require(
    accounts.allSatisfy { labels.account($0.id) == reordered.account($0.id) }
      && portfolios.allSatisfy { labels.portfolio($0.id) == reordered.portfolio($0.id) },
    "Importbeschriftungen bleiben bei geänderter Reihenfolge stabil")

  let accountRow = Transaction(
    id: "cash", ownerType: "account", ownerId: sharedId, type: "DIVIDENDS",
    date: "2025-01-01", amount: "50", currency: "EUR", shares: "0", securityId: sharedId)
  var depotRow = accountRow
  depotRow.ownerType = "portfolio"
  let fromPreview = Security(id: "new", name: "Aus Beleg", currency: "EUR")
  let previewLabels = BookingImportLabels(document, newSecurities: [fromPreview])
  try require(
    previewLabels.owner(accountRow) == "Konto · " + labels.account(sharedId)
      && previewLabels.owner(depotRow) == "Depot · " + labels.portfolio(sharedId)
      && previewLabels.security(accountRow.securityId) == security.name
      && previewLabels.security(fromPreview.id) == fromPreview.name,
    "CSV- und PDF-Vorschau lösen Konto, Depot und Wertpapier bei gemeinsamer ID typisiert auf")
}

try checkBookingImportLabels()

@MainActor func checkSecurityPlanLaunch() throws {
  let preferred = Security(id: UUID().uuidString, name: "Wertpapier", currency: "EUR")
  let sameName = Security(id: UUID().uuidString, name: preferred.name, currency: "EUR")
  let account = Account(id: UUID().uuidString, name: "Konto", currency: "EUR")
  let portfolio = Portfolio(
    id: UUID().uuidString, name: "Depot", referenceAccountId: account.id)
  let document = PortfolioDocument(
    securities: [sameName, preferred], accounts: [account], portfolios: [portfolio])
  let project = UUID()
  let launch = SecurityPlanLaunch(securityId: preferred.id, project: project)
  guard let selected = launch.security(in: document, project: project) else {
    throw CheckFailure(description: "Vorausgewähltes Wertpapier fehlt")
  }
  try require(
    selected == preferred && document.plans.isEmpty && document.transactions.isEmpty,
    "Öffnen oder Verwerfen wählt den gleichnamigen Titel per ID ohne Buchung oder Sparplan")
  let plan = InvestmentPlan(
    id: UUID().uuidString, name: "Sparplan", securityId: selected.id, portfolioId: portfolio.id,
    accountId: account.id, start: "2025-01-07T00:00", amount: "25", type: "PURCHASE_OR_DELIVERY")
  var wrongProject = document
  let wrongProjectResult: Void? = try? applyInvestmentPlanDraft(
    plan, launch: launch, project: UUID(), to: &wrongProject)
  var removed = document
  removed.securities.removeLast()
  let removedResult: Void? = try? applyInvestmentPlanDraft(
    plan, launch: launch, project: project, to: &removed)
  try require(
    wrongProjectResult == nil && wrongProject == document && removedResult == nil
      && removed.plans.isEmpty && launch.security(in: removed, project: project) == nil,
    "Projektwechsel oder entfernter Titel lassen den Sparplanentwurf nicht speichern")
  var stored = document
  try applyInvestmentPlanDraft(plan, launch: launch, project: project, to: &stored)
  let duplicateResult: Void? = try? applyInvestmentPlanDraft(
    plan, launch: launch, project: project, to: &stored)
  let reloaded = try parsePortfolioXML(exportPortfolioXML(stored))
  let saved = reloaded.plans.first
  try require(
    duplicateResult == nil && stored.plans.first?.id == plan.id && reloaded.plans.count == 1
      && saved?.sourcePath != nil && saved?.name == plan.name && saved?.amount == plan.amount
      && saved?.securityId == preferred.id && saved?.portfolioId == portfolio.id
      && saved?.accountId == account.id && saved?.transactionIds == []
      && reloaded.transactions.isEmpty,
    "Sparplan-Neuanlage schreibt genau einen Plan mit Titel-, Depot- und Kontoreferenz ins PP-XML")
}

try checkSecurityPlanLaunch()

@MainActor func checkBookingCopyDraft() throws {
  let xml = try String(contentsOfFile: "reference/synthetic.xml", encoding: .utf8)
  let document = try parsePortfolioXML(
    xml.replacingOccurrences(
      of: "<date>2025-01-01T00:00</date>",
      with: "<date>2025-01-01T09:43:27.123456789</date><note>Original &amp; geprüft</note>"))
  guard let original = document.transactions.first(where: { $0.type == "DEPOSIT" }) else {
    throw CheckFailure(description: "Originalbuchung fehlt")
  }
  let stamp = DocumentStamp(identity: UUID(), revision: 42)
  guard let draft = BookingCopyDraft(sourceId: original.id, document: document, stamp: stamp),
    let date = WorkbenchFormat.day(original.date)
  else { throw CheckFailure(description: "Duplizierentwurf fehlt") }
  try require(
    draft.source == original && document.transactions.contains(original)
      && original.sourcePath != nil && original.note == "Original & geprüft",
    "Öffnen und Abbrechen eines Entwurfs lassen die importierte Quellbuchung unverändert")

  let copy = try draft.transaction(
    ownerId: original.ownerId, type: original.type, date: date,
    time: WorkbenchFormat.transactionTime(original.date), amount: original.amount,
    note: original.note ?? "", in: document, stamp: stamp)
  try require(
    copy.id != original.id && copy.ownerId == original.ownerId && copy.type == original.type
      && copy.date == "2025-01-01T09:43:27.123456789" && copy.amount == original.amount
      && copy.currency == original.currency && copy.note == original.note
      && copy.sourcePath == nil && copy.crossEntryId == nil,
    "Neuanlage übernimmt Datum und Zeit einschließlich Nanosekunden mit eigener ID und ohne Quellpfad")

  let edited = try draft.transaction(
    ownerId: original.ownerId, type: "INTEREST", date: date, time: "11:12:13", amount: "7,50",
    note: " Geändert ", in: document, stamp: stamp)
  try require(
    edited.id != copy.id && edited.type == "INTEREST" && edited.date == "2025-01-01T11:12:13"
      && edited.amount == "7.5" && edited.note == "Geändert" && document.transactions.contains(original),
    "Entwurfsfelder sind bearbeitbar, das Original bleibt unverändert")

  var stored = document
  try LedgerCommands.upsert(copy, in: &stored)
  let reloaded = try parsePortfolioXML(exportPortfolioXML(stored))
  let restored = reloaded.transactions.first { $0.id == copy.id }
  try require(
    reloaded.transactions.count == document.transactions.count + 1
      && reloaded.transactions.contains(original) && restored?.date == original.date
      && restored?.ownerId == original.ownerId && restored?.sourcePath != original.sourcePath,
    "Einmaliges Speichern erhält den Originalknoten und erzeugt einen getrennten PP-XML-Knoten")

  func finish(_ document: PortfolioDocument, stamp: DocumentStamp) -> Transaction? {
    try? draft.transaction(
      ownerId: original.ownerId, type: original.type, date: date,
      time: WorkbenchFormat.transactionTime(original.date), amount: original.amount,
      note: original.note ?? "", in: document, stamp: stamp)
  }
  var removed = document
  removed.transactions.removeAll { $0.id == original.id }
  try require(
    finish(document, stamp: DocumentStamp(identity: UUID(), revision: 42)) == nil
      && finish(document, stamp: DocumentStamp(identity: stamp.identity, revision: 43)) == nil
      && finish(removed, stamp: stamp) == nil,
    "Altes Projekt, alte Revision und gelöschte Quelle sperren die Neuanlage")

  var paired = original
  paired.crossEntryId = "pair"
  var withUnits = original
  withUnits.units = [TransactionUnit(type: "FEE", amount: "1", currency: original.currency)]
  var withSecurity = original
  withSecurity.securityId = document.securities.first?.id
  var planned = document
  planned.plans = [
    InvestmentPlan(
      id: "plan", name: "Plan", accountId: original.ownerId, start: "2025-01-01", amount: "25",
      type: "DEPOSIT", transactionIds: [original.id])
  ]
  var foreign = document
  foreign.accounts.append(Account(id: "usd", name: "USD", currency: "USD"))
  let wrongCurrency = try? draft.transaction(
    ownerId: "usd", type: original.type, date: date, time: "", amount: original.amount,
    note: "", in: foreign, stamp: stamp)
  try require(
    !BookingCopyDraft.supports(paired, in: document)
      && !BookingCopyDraft.supports(withUnits, in: document)
      && !BookingCopyDraft.supports(withSecurity, in: document)
      && BookingCopyDraft(sourceId: original.id, document: planned, stamp: stamp) == nil
      && wrongCurrency == nil,
    "Gegenbuchung, Units, Wertpapier, Sparplanreferenz und Währungswechsel werden nicht kopiert")
}

try checkBookingCopyDraft()

var noteDocument = try parsePortfolioXML(
  String(contentsOfFile: "reference/synthetic.xml", encoding: .utf8))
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
  throw CheckFailure(description: "NOTE und Split fehlen nach XML-Rundlauf")
}
let noteReference = SecurityNoteReference(index: 1, event: initialNotes[1])
try require(
  noteReference.event.type == "NOTE" && noteReference.event.details == "Merker"
    && noteReference.event.sourcePath != nil && initialNotes[0].type == protectedSplit.type,
  "Eigene Wertpapiernotiz bleibt neben dem vorhandenen Split im PP-XML erhalten")
let escapedNote = "Bearbeitet & geprüft <Plan> \"Details\""
try changeSecurityNote(
  .save(date: "2025-01-04", message: escapedNote), securityId: noteSecurityId,
  original: noteReference, in: &noteDocument)
let changedNoteXML = try exportPortfolioXML(noteDocument)
noteDocument = try parsePortfolioXML(changedNoteXML)
guard let changedNotes = noteDocument.securities[0].events, changedNotes.count == 2 else {
  throw CheckFailure(description: "Bearbeitete Wertpapiernotiz fehlt")
}
try require(
  changedNotes[1].date == "2025-01-04" && changedNotes[1].details == escapedNote
    && changedNoteXML.contains("&amp; geprüft &lt;Plan&gt;")
    && changedNoteXML.contains("<noteMetadata>behalten</noteMetadata>"),
  "Notizbearbeitung kodiert Text korrekt und erhält unbekannte XML-Kindmetadaten")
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
    "Split und zwischenzeitlich geänderte Notiz bleiben geschützt")
} else {
  throw CheckFailure(description: "Geschütztes Wertpapierereignis wurde entfernt")
}
try changeSecurityNote(
  .remove, securityId: noteSecurityId,
  original: SecurityNoteReference(index: 1, event: changedNotes[1]), in: &noteDocument)
let afterNoteRemoval = try parsePortfolioXML(exportPortfolioXML(noteDocument))
try require(
  afterNoteRemoval.securities[0].events?.map(\.type) == ["STOCK_SPLIT"],
  "Löschen entfernt nach XML-Rundlauf ausschließlich die bestätigte Wertpapiernotiz")
@MainActor func checkBookingJournal() throws {
  var journalDocument = lookupDocument
  journalDocument.securities[0].wkn = "AB1234"
  journalDocument.transactions[0].amount = "100.95"
  journalDocument.transactions[1].amount = "100.95"
  journalDocument.transactions[1].shares = "1.23456"
  journalDocument.transactions[1].units = [
    TransactionUnit(type: "FEE", amount: "1.5", currency: "USD"),
    TransactionUnit(type: "TAX", amount: "0.22", currency: "USD"),
  ]
  let purchase = journalDocument.transactions[1]
  let deposit = PortfolioCore.Transaction(
    id: "remaining", ownerType: "account", ownerId: euroAccount.id, type: "DEPOSIT",
    date: "2025-03-01", amount: "430", currency: "EUR", shares: "0", note: "Verbleibt")
  let outgoing = PortfolioCore.Transaction(
    id: "outgoing", ownerType: "account", ownerId: euroAccount.id, type: "TRANSFER_OUT",
    date: "2025-04-01", amount: "90", currency: "EUR", shares: "0", crossEntryId: "fx")
  let incoming = PortfolioCore.Transaction(
    id: "incoming", ownerType: "account", ownerId: dollarAccount.id, type: "TRANSFER_IN",
    date: "2025-04-01", amount: "100", currency: "USD", shares: "0", crossEntryId: "fx")
  journalDocument.transactions += [deposit, outgoing, incoming]
  let group = PortfolioGroup(
    id: "journal-group", name: "Teilkonto", portfolioIds: [], accountIds: [dollarAccount.id],
    weights: [dollarAccount.id: 5000])
  journalDocument.portfolioGroups = [group]
  journalDocument.plans = [
    InvestmentPlan(
      id: "journal-plan", name: "Sparplan", securityId: searchSecurity.id,
      portfolioId: secondPortfolio.id, accountId: dollarAccount.id, start: "2025-01-02",
      amount: "100.95", transactionIds: [purchase.id])
  ]
  let journal = BookingJournal(journalDocument)
  try require(
    journal.rows(scope: .all) == [purchase, deposit, outgoing]
      && journal.rows(scope: .owner(.account(dollarAccount.id))).map(\.id) == [cashTrade.id, incoming.id],
    "Gesamtjournal entdoppelt Geschäfte, Kontojournal zeigt eigene gespeicherte Beine")
  let grouped = journal.rows(scope: .group(group.id))
  try require(
    grouped == [purchase, outgoing]
      && journal.counterpartNames(for: grouped)[purchase.id] == dollarAccount.name,
    "Gruppenjournal bezieht Gegenbesitzer ein und zeigt Originalbetrag, Units und Typ")
  for search in [" US1234567890 ", "ab1234", "APPL", "Dollarreserve", "100,9", "1,235"] {
    try require(
      journal.rows(scope: .all, search: search).contains(purchase),
      "Journal-Suche findet Kennung, Gegenkonto oder deutsches Zahlenpräfix (\(search))")
  }
  try require(
    journal.rows(scope: .all, search: "10,0").isEmpty,
    "Dezimale Präfixsuche verlangt denselben Vorkommaanteil")
  for search in ["100,9", "1,235", "Verbleibt"] {
    try require(
      journal.rows(scope: .all, search: search, includeFinancialDetails: false).isEmpty,
      "Journal-Suche mit ausgeblendeten Werten berücksichtigt Betrag, Stück und Notiz nicht")
  }
  try require(
    journal.rows(scope: .all, search: "AB1234", includeFinancialDetails: false) == [purchase],
    "Journal-Suche mit ausgeblendeten Werten findet weiterhin Wertpapierkennungen")
  try require(
    journal.rows(scope: .all, kind: BookingKindGroup.taxes.rawValue) == [purchase]
      && journal.rows(scope: .all, kind: BookingKindGroup.fees.rawValue) == [purchase]
      && journal.rows(scope: .all, kind: BookingKindGroup.transfers.rawValue) == [outgoing]
      && bookingCreationType(BookingKindGroup.trades.rawValue) == nil,
    "Buchungsgruppen berücksichtigen Units, Überträge und passende Erfassungsvorgaben")
  let clipped = visibleBookingSelection(
    [purchase.id, deposit.id],
    rows: journal.rows(scope: .group(group.id), dates: "2025-01-01"..."2025-02-01"))
  try require(
    clipped == [purchase], "Filterwechsel schließt ausgeblendete Buchungen aus der Auswahl aus")
  let csv = exportBookingRows([outgoing, purchase], document: journalDocument)
  let lines = csv.components(separatedBy: "\r\n")
  try require(
    lines.count == 3 && lines[1].contains("TRANSFER_OUT") && lines[2].contains("100.95")
      && !csv.contains("Verbleibt"),
    "CSV enthält nur die gewählte Ansicht beziehungsweise Auswahl in Tabellenreihenfolge")
  let initial = try parsePortfolioXML(exportPortfolioXML(journalDocument))
  var deleted = initial
  let ids: Set<String> = [purchase.id, incoming.id, outgoing.id]
  let affected = BookingJournal(initial).affectedRows(deleting: ids)
  let deletionCount = try LedgerCommands.deleteTransactions(ids, in: &deleted)
  let reparsed = try parsePortfolioXML(exportPortfolioXML(deleted))
  let reparsedGroup = reparsed.portfolioGroups?.first
  try require(
    affected.count == 4 && deletionCount == affected.count
      && reparsed.transactions.map(\.id) == [deposit.id]
      && reparsed.plans.first?.transactionIds.isEmpty == true
      && reparsedGroup?.accountIds == group.accountIds
      && reparsedGroup?.portfolioIds == group.portfolioIds
      && group.accountIds.allSatisfy { reparsedGroup?.accountWeight($0) == group.accountWeight($0) }
      && group.portfolioIds.allSatisfy { reparsedGroup?.portfolioWeight($0) == group.portfolioWeight($0) },
    "Bestätigte Sammellöschung entfernt ausgewählte Paare und Planlinks genau einmal im XML-Rundlauf"
  )
}

try checkBookingJournal()

private struct RebalancingViewGolden: Decodable {
  struct Scenario: Decodable {
    struct Item: Decodable {
      let id: String
      let change: String
      let exact: Bool
      let ambiguous: Bool
    }
    let amount: String
    let items: [Item]
  }
  let rebalanceDate: String
  let rebalance: [Scenario]
}

@MainActor func checkRebalancingView() throws {
  func golden(_ name: String) throws -> RebalancingViewGolden {
    try JSONDecoder().decode(
      RebalancingViewGolden.self,
      from: Data(
        contentsOf: URL(
          fileURLWithPath: "reference/\(name).pp-0.90.0.json")))
  }
  func referenceDocument(_ name: String) throws -> PortfolioDocument {
    try parsePortfolioXML(String(contentsOfFile: "reference/\(name).xml", encoding: .utf8))
  }
  var original = try referenceDocument("synthetic")
  let stockId = original.securities[0].id
  let cashId = original.accounts[0].id
  let stocks = Classification(
    id: "stocks", name: "Aktien", weight: "2000",
    assignments: [ClassificationAssignment(vehicleId: stockId, weight: "5000")])
  let cash = Classification(
    id: "cash", name: "Geld", weight: "4000",
    assignments: [ClassificationAssignment(vehicleId: cashId, weight: "10000")])
  let other = Classification(
    id: "other", name: "Weitere Aktien", weight: "4000",
    assignments: [ClassificationAssignment(vehicleId: stockId, weight: "5000")])
  let taxonomy = Taxonomy(
    id: "rebalancing", name: "Ziel",
    root: Classification(
      id: "root", name: "Vermögen", children: [stocks, cash, other]))
  original.taxonomies = [taxonomy]
  let included = assignedRebalancingVehicles(taxonomy.root)
  try require(
    included == [stockId, cashId],
    "Überlappende Zuordnungen erscheinen nur einmal in der Anlageauswahl")

  var draft = RebalancingDraft()
  let withoutFlow = try draft.signedAmount()
  try require(withoutFlow == "0", "Umschichtung ohne Kapitalfluss bleibt eine Berechnung")
  draft.direction = .withdrawal
  draft.amount = "100,00"
  let amount = try draft.signedAmount()
  let inexact = try golden("rebalance-inexact")
  let proposal = try draft.method.calculate(
    document: original, taxonomyId: taxonomy.id,
    options: OverviewOptions(date: inexact.rebalanceDate, from: inexact.rebalanceDate),
    amount: amount, included: included)
  guard let expected = inexact.rebalance.first(where: { $0.amount == "-10000" }),
    let stock = proposal.items.first(where: { $0.id == stockId })
  else { throw CheckFailure(description: "Originalvorschlag für Entnahme fehlt") }
  try require(
    amount == "-100" && proposal.items.count == expected.items.count
      && expected.items.allSatisfy { item in
        proposal.items.contains {
          $0.id == item.id && $0.exact == item.exact && $0.ambiguous == item.ambiguous
            && WorkbenchFormat.decimal($0.change).map { $0 * 100 }
              == WorkbenchFormat.decimal(item.change)
        }
      }
      && rebalancingSolutionLabel(stock) == "Eindeutig · Zielabweichung"
      && proposal.warnings.contains { $0.contains("Cent abweichen") },
    "Allgemeine Entnahme zeigt Originalbeträge, Zielabweichung und Warnung für überlappende Gewichte"
  )

  var parentDocument = try referenceDocument("rebalance-multiple")
  let parentAsset = parentDocument.accounts[1].id
  var directStocks = stocks
  directStocks.weight = "6000"
  directStocks.assignments[0].weight = "10000"
  let parent = Taxonomy(
    id: taxonomy.id, name: taxonomy.name,
    root: Classification(
      id: taxonomy.root.id, name: taxonomy.root.name, children: [directStocks, cash],
      assignments: [ClassificationAssignment(vehicleId: parentAsset, weight: "10000")]))
  parentDocument.taxonomies = [parent]
  let originalParent = try golden("rebalance-parent")
  let parentOptions = OverviewOptions(
    date: originalParent.rebalanceDate, from: originalParent.rebalanceDate)
  let nested = try RebalancingMethod.general.calculate(
    document: parentDocument, taxonomyId: parent.id, options: parentOptions, amount: "0",
    included: assignedRebalancingVehicles(parent.root))
  guard let firstAmbiguous = nested.items.first(where: \.ambiguous) else {
    throw CheckFailure(description: "Mehrdeutiger Vorschlag fehlt")
  }
  var bothFlags = firstAmbiguous
  bothFlags.exact = false
  try require(
    nested.items.count == 3 && rebalancingSolutionLabel(bothFlags) == "Mehrdeutig · Zielabweichung"
      && nested.warnings.contains { $0.contains("Cent abweichen") },
    "Direkte Elternzuordnung und gleichzeitige Mehrdeutigkeit/Zielabweichung bleiben erkennbar")
  let excludedParent = Result {
    try RebalancingMethod.general.calculate(
      document: parentDocument, taxonomyId: parent.id, options: parentOptions, amount: "0",
      included: [stockId, cashId])
  }
  if case .failure = excludedParent {
    try require(true, "Ausgeschlossene direkt zugeordnete Anlage erhält keinen Vorschlag")
  } else {
    throw CheckFailure(description: "Abgewählte Elternanlage wurde in Vorschlag einbezogen")
  }
}

try checkRebalancingView()

@MainActor func checkDividendPresentation() throws {
  let eventDocument = try parsePortfolioXML(
    String(
      contentsOfFile: "reference/security-events-null.xml", encoding: .utf8))
  guard var security = eventDocument.securities.first else {
    throw CheckFailure(description: "Wertpapier für Dividendenereignisse fehlt")
  }
  let originalRows = DividendEventRow.rows(security.events ?? [])
  try require(
    originalRows.count == 3 && originalRows.map(\.exDate) == ["2025-04-01", nil, nil]
      && originalRows.map(\.paymentDate) == [nil, "2025-03-15", nil]
      && originalRows.map(\.amountLabel) == ["4,56 USD", "1,23 EUR", "7,89 EUR"]
      && originalRows[1].sourceLabel == "Fixture",
    "PP-Dividendenereignisse zeigen Ex-Datum, Zahlungstag und Originalwährung unabhängig an")
  let fullEvent = SecurityEvent(
    date: "2025-03-01", type: "DIVIDEND_PAYMENT", source: "divvydiary.com",
    paymentDate: "2025-03-15", amount: "0.25", currency: "USD")
  let openEvent = SecurityEvent(date: "2025-02-30", type: "DIVIDEND_PAYMENT")
  security.events = [openEvent, fullEvent]
  let rows = DividendEventRow.rows(security.events ?? [])
  try require(
    rows[0].sourceLabel == "DivvyDiary" && rows[1].exDate == nil && rows[1].paymentDate == nil
      && rows[1].amountLabel == "Offen" && rows[1].sourceLabel == "Offen",
    "Unbekannte Dividendenfelder erscheinen offen, die Anbieterbezeichnung ist lesbar")
  security.events = [fullEvent]
  let importedTime = "2025-05-31T07:35:08.123456"
  var draft = DividendExDateDraft(importedTime)
  let proposal = try DividendExDateProposal.find(for: security, bookingDay: "2025-03-17")
  try require(
    proposal?.exDate == "2025-03-01" && draft.value == importedTime
      && proposal?.isCurrent(for: security.id, bookingDay: "2025-03-17") == true
      && proposal?.isCurrent(for: security.id, bookingDay: "2025-03-18") == false
      && proposal?.isCurrent(for: "other", bookingDay: "2025-03-17") == false,
    "Ex-Datum-Vorschlag ändert die Eingabe nicht und bleibt an Titel und Buchungsdatum gebunden")
  if let proposal { draft.choose(proposal.exDate) }
  try require(
    draft.value == "2025-03-01T00:00:00", "Explizite Übernahme setzt das Ex-Datum um Mitternacht")
  draft.choose("2025-05-31")
  try require(
    draft.value == importedTime,
    "Beim ursprünglichen Ex-Tag bleibt die importierte Uhrzeit exakt erhalten")
  draft.clear()
  try require(draft.value == nil, "Ex-Datum lässt sich ausdrücklich entfernen")

  var booking = try parsePortfolioXML(
    String(contentsOfFile: "reference/synthetic.xml", encoding: .utf8))
  guard let index = booking.transactions.firstIndex(where: { $0.type == "DIVIDENDS" }) else {
    throw CheckFailure(description: "Dividendenbuchung für XML-Prüfung fehlt")
  }
  let id = booking.transactions[index].id
  booking.transactions[index].exDate = importedTime
  var imported = try parsePortfolioXML(exportPortfolioXML(booking))
  guard let importedIndex = imported.transactions.firstIndex(where: { $0.id == id }) else {
    throw CheckFailure(description: "Dividendenbuchung nach XML-Rundlauf fehlt")
  }
  let importedDraft = DividendExDateDraft(imported.transactions[importedIndex].exDate)
  imported.transactions[importedIndex].exDate = draft.value
  let cleared = try parsePortfolioXML(exportPortfolioXML(imported))
  try require(
    importedDraft.value == importedTime
      && cleared.transactions.first(where: { $0.id == id })?.exDate == nil,
    "PP-XML erhält die importierte Ex-Uhrzeit und übernimmt ein späteres Entfernen")
}

try checkDividendPresentation()

@MainActor func checkDashboardLayoutEditing() throws {
  let originalDocument = try parsePortfolioXML(
    String(
      contentsOfFile: "reference/dashboard-reorder.xml", encoding: .utf8))
  guard let original = originalDocument.dashboards.first else {
    throw CheckFailure(description: "Dashboard für Layoutprüfung fehlt")
  }
  let a = original.columns[0].widgets[0]
  let b = original.columns[0].widgets[1]
  let c = original.columns[1].widgets[0]
  let fresh = DashboardWidget(type: "HEADING", label: "Neu")
  var draft = original
  draft.columns.append(DashboardColumn(weight: 20, widgets: [fresh]))
  let movedColumn = moveDashboardColumn(from: 2, to: 0, in: &draft.columns)
  try require(
    movedColumn
      && draft.columns.map(\.sourcePath) == [
        nil, original.columns[0].sourcePath, original.columns[1].sourcePath,
      ],
    "Spaltenverschiebung übernimmt dieselben Originalpfade neben neuen Spalten")
  let down = moveDashboardWidget(
    from: DashboardPosition(column: 1, widget: 0), to: DashboardPosition(column: 1, widget: 1),
    in: &draft.columns)
  let across = moveDashboardWidget(
    from: DashboardPosition(column: 1, widget: 1), to: DashboardPosition(column: 0, widget: 0),
    in: &draft.columns)
  let inserted = moveDashboardWidget(
    from: DashboardPosition(column: 0, widget: 1), to: DashboardPosition(column: 1, widget: 0),
    in: &draft.columns)
  try require(
    down && across && inserted && draft.columns.map(\.widgets) == [[a], [fresh, b], [c]],
    "Widgets verschieben sich innerhalb und zwischen Spalten ohne Konfigurations- oder Pfadänderung"
  )
  let beforeInvalid = draft.columns
  let invalid = moveDashboardWidget(
    from: DashboardPosition(column: 1, widget: 0), to: DashboardPosition(column: 0, widget: 2),
    in: &draft.columns)
  try require(
    !invalid && draft.columns == beforeInvalid,
    "Ungültiges Verschiebeziel lässt das Layout unverändert")
  var changedElsewhere = originalDocument
  changedElsewhere.dashboards[0].name = "Zwischenzeitlich geändert"
  let staleEdit = Result {
    try updateDashboardDraft(draft, original: original, in: &changedElsewhere)
  }
  if case .failure = staleEdit {
    try require(
      changedElsewhere.dashboards[0].columns == original.columns,
      "Veralteter Editor überschreibt keine neuere Dashboard-Version")
  } else {
    throw CheckFailure(description: "Veraltete Dashboard-Änderung wurde gespeichert")
  }
  var candidate = originalDocument
  try updateDashboardDraft(draft, original: original, in: &candidate)
  let xml = try exportPortfolioXML(candidate)
  let reopened = try parsePortfolioXML(xml)
  try require(
    reopened.dashboards[0].columns.map(\.weight) == [20, 40, 60]
      && reopened.dashboards[0].columns.map { $0.widgets.map(\.label) } == [
        ["A"], ["Neu", "B"], ["C"],
      ]
      && xml.contains("extension=\"keep-config\"")
      && xml.contains("<unknownData marker=\"A\">alpha</unknownData>")
      && xml.contains("<unknownLink reference=") && xml.contains("<securityLink reference="),
    "PP-XML-Rundlauf speichert verschobene Widgets und Spalten mit unbekannten Metadaten und Links")
}

try checkDashboardLayoutEditing()
count += try runAppModelChecks()
count += try runAppModelPortfolioLifecycleChecks()
count += try runDocumentReplacementChecks()
count += try runEditorSessionChecks()
count += try runPlanPreviewChecks()
count += try runPDFImportDetailChecks()
count += try runAppModelTransferChecks()
count += try runAppModelSecurityCSVChecks()
count += try runAppModelPositionCSVChecks()
count += try runAppModelTypedGroupChecks()
count += try runAppModelDeliveryReversalChecks()
try runTypedLedgerOwnerChecks { try require($0, $1) }
try checkDashboardYearlyHeatmap()
try checkDashboardMonthlyHeatmap()
count += try runInvestmentHeatmapViewChecks()

print("\(count) native Ansichts- und CSV-Prüfungen bestanden.")
