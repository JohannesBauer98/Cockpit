import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

func runLatestQuoteChecks() throws -> Int {
  var count = 0
  func check(_ value: Bool, _ label: String) throws {
    try require(value, label)
    count += 1
  }
  let yahoo = Data(
    #"{"chart":{"result":[{"meta":{"currency":"GBp","regularMarketTime":1735776000,"exchangeTimezoneName":"America/New_York","regularMarketPrice":1234.56789,"regularMarketDayHigh":1300,"regularMarketDayLow":0,"regularMarketVolume":9223372036854775807}}]}}"#
      .utf8)
  let parsed = try parseYahooLatestQuote(yahoo, currency: "GBP")!
  try check(
    parsed.price == Price(date: "2025-01-01", value: "12.3456789")
      && parsed.details == .init(high: "13", low: "0", volume: "9223372036854775807"),
    "Yahoo Latest nutzt Börsenzeitzone, Pence-Faktor und vollständiges Int64-Volumen")
  var rejected = false
  do { _ = try parseYahooLatestQuote(yahoo, currency: "EUR") } catch { rejected = true }
  try check(rejected, "Aktueller Yahoo-Kurs mit fremder Währung wird abgewiesen")
  let pp = try parsePPLatestQuote(Data(#"{"t":1735776000,"c":123.45678901,"h":null,"l":0}"#.utf8))!
  try check(
    pp.price.value == "123.45678901" && pp.details.high == nil && pp.details.low == "0"
      && pp.details.volume == nil, "PP Latest unterscheidet unbekannte Werte von null")
  let intraday = Data(
    "timestamp,open,high,low,close,volume\n2025-01-02 15:00:00,100,103,99,102.12345678,5000000000\n2025-01-02 14:59:00,100,101,99,100.5,12\n"
      .utf8)
  let alpha = try parseAlphaVantageLatestQuote(intraday)!
  try check(
    alpha.price == Price(date: "2025-01-02", value: "102.12345678")
      && alpha.details.volume == "5000000000",
    "Alpha Latest verwendet erste Intraday-Zeile und Long-Volumen")
  let twelve = try parseTwelveDataLatestQuote(
    Data(#"{"price":"148.79000"}"#.utf8), date: "2025-01-02")!
  try check(
    twelve.price == Price(date: "2025-01-02", value: "148.79")
      && twelve.details == .init(),
    "Twelve Data liefert aktuellen Preis mit unbekannten OHLC-Werten")

  let source = Security(
    id: "latest", name: "Latest", currency: "EUR", ticker: "OLD", feed: "YAHOO",
    feedUrl: "https://example.org/history", latestFeed: "GENERIC-JSON",
    latestFeedURL: "https://example.org/latest",
    feedProperties: [
      "TICKER-SYMBOL-LATEST": "NEW", "GENERIC-JSON-DATE": "$.history[*].date",
      "GENERIC-JSON-CLOSE": "$.history[*].close", "GENERIC-JSON-DATE-LATEST": "$.date",
      "GENERIC-JSON-CLOSE-LATEST": "$.price", "GENERIC-JSON-HIGH-LATEST": "$.high",
    ], prices: [Price(date: "2025-01-01", value: "100")],
    latest: Price(date: "2025-01-02", value: "101"),
    latestDetails: .init(high: "105", low: "99", volume: "10"))
  let configured = configuredLatestSecurity(for: source)
  try check(
    configured.feed == "GENERIC-JSON" && configured.ticker == "NEW"
      && configured.feedUrl == source.latestFeedURL && source.ticker == "OLD"
      && configured.feedProperties?["GENERIC-JSON-DATE"] == "$.date"
      && configured.feedProperties?["GENERIC-JSON-HIGH"] == "$.high",
    "Latest-Konfiguration verwendet eine separate Fetch-Kopie mit eigenen JSON-Pfaden")
  var fallback = source
  fallback.latestFeed = nil
  let inherited = configuredLatestSecurity(for: fallback)
  try check(
    inherited.feed == "YAHOO" && inherited.feedUrl == fallback.feedUrl
      && inherited.ticker == "NEW",
    "Leerer Latest-Provider erbt historische Quelle und separaten Ticker")
  var eligibility = source
  eligibility.latestFeed = "PP"
  eligibility.feedProperties = nil
  eligibility.ticker = "NVD.F"
  try check(
    !canRequestLatestQuote(for: eligibility), "Europäische PP-Symbole lösen keinen Latest-Login aus"
  )
  eligibility.ticker = "BRK.B"
  try check(
    canRequestLatestQuote(for: eligibility),
    "US-Aktienklassen mit Punkt bleiben für Latest zulässig")
  var current = source
  current.prices.append(.init(date: "2025-01-03", value: "109"))
  let replacement = LatestQuote(price: Price(date: "2024-12-31", value: "80"), source: "Test")
  try mergeDownloadedLatestQuote(replacement, snapshot: source, into: &current)
  try check(
    current.latest == replacement.price && current.latestDetails == .init()
      && current.prices.count == 2,
    "Latest-Update ersetzt wie PP auch ältere Werte und erhält Historienänderungen")
  let unchanged = current
  try mergeDownloadedLatestQuote(nil, snapshot: source, into: &current)
  try check(current == unchanged, "Fehlendes Latest-Ergebnis löscht keinen gespeicherten Kurs")
  current = source
  current.latestDetails?.high = "106"
  let manuallyEdited = current
  rejected = false
  do { try mergeDownloadedLatestQuote(replacement, snapshot: source, into: &current) } catch {
    rejected = true
  }
  try check(
    rejected && current == manuallyEdited,
    "Latest-Abruf überschreibt keine gleichzeitigen OHLC-Änderungen")
  current = source
  try mergeDownloadedQuotes(
    .init(
      prices: [.init(date: "2025-01-03", value: "102")],
      source: "Test", latestQuote: replacement), snapshot: source, into: &current,
    today: "2025-01-05")
  try check(
    current.latest == source.latest && current.latestDetails == source.latestDetails,
    "Historienabruf übernimmt keinen Latest-Datensatz als Seiteneffekt")
  current = source
  current.latestFeedURL = "https://example.org/changed"
  rejected = false
  do { try mergeDownloadedLatestQuote(replacement, snapshot: source, into: &current) } catch {
    rejected = true
  }
  try check(
    rejected && current.latest == source.latest, "Geänderte Latest-URL sperrt alte Abrufantwort")

  let generic = try parseJSONQuotes(
    Data(#"{"date":"2025-01-02","close":"100","high":"102","low":null,"volume":"123.6"}"#.utf8),
    properties: [
      "GENERIC-JSON-DATE": "$.date", "GENERIC-JSON-CLOSE": "$.close",
      "GENERIC-JSON-HIGH": "$.high", "GENERIC-JSON-LOW": "$.low",
      "GENERIC-JSON-VOLUME": "$.volume", "GENERIC-JSON-FACTOR": "0.01",
    ])
  try check(
    generic.latestQuote?.details == .init(high: "1.02", low: "0", volume: "124"),
    "JSON-Kursfaktor gilt auch für OHLC; vorhandenes null wird null und String-Volumen gerundet")

  struct CoinOracle: Decodable {
    struct Scenario: Decodable {
      var timeZone: String
      var quotes: [Price]
    }
    var scenarios: [Scenario]
  }
  let input =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: ReferenceCase(id: "market/coingecko-dates").file("metadata/coingecko-dates.json")))
    as! [String: Any]
  let rows = input["prices"] as! [[Any]]
  let original = try JSONDecoder().decode(
    CoinOracle.self,
    from: Data(contentsOf: ReferenceCase(id: "market/coingecko-dates").file("oracle/coingecko-dates")))
  for scenario in original.scenarios {
    for (row, expected) in zip(rows, scenario.quotes) {
      let actual = try parseCoinGeckoQuotes(
        JSONSerialization.data(withJSONObject: ["prices": [row]]),
        timeZone: TimeZone(identifier: scenario.timeZone)!)
      let unscaled = NSDecimalNumber(decimal: Decimal(string: expected.value)! / 100_000_000)
        .stringValue
      try check(
        actual.prices == [.init(date: expected.date, value: unscaled)],
        "CoinGecko Datum und Wert entsprechen Original in \(scenario.timeZone)")
    }
  }
  struct ProviderInputs: Decodable {
    struct Case: Decodable {
      var id: String
      var provider: String
      var body: String
      var currency: String?
      var datePath: String?
      var closePath: String?
      var highPath: String?
      var lowPath: String?
      var volumePath: String?
      var factor: String?
    }
    var cases: [Case]
  }
  struct ProviderOracle: Decodable {
    struct Row: Decodable {
      var date: String
      var value: String
      var high: String
      var low: String
      var volume: String
    }
    struct Case: Decodable {
      var id: String
      var quotes: [Row]
      var errors: [String]
    }
    var cases: [Case]
  }
  let providerInput = try JSONDecoder().decode(
    ProviderInputs.self,
    from: Data(contentsOf: ReferenceCase(id: "market/latest-provider-fixtures").file("metadata/latest-provider-fixtures.json")))
  let providerOriginal = try JSONDecoder().decode(
    ProviderOracle.self,
    from: Data(
      contentsOf: ReferenceCase(id: "market/latest-provider-fixtures").file("oracle/latest-provider-fixtures")))
  func quoteString(_ scaled: String) -> String {
    NSDecimalNumber(decimal: Decimal(string: scaled)! / 100_000_000).stringValue
  }
  for fixture in providerInput.cases {
    let expected = providerOriginal.cases.first { $0.id == fixture.id }!
    guard expected.errors.isEmpty else {
      throw CheckFailure(description: "Originalprovider meldet Fehler")
    }
    var actual: [LatestQuote] = []
    let body = Data(fixture.body.utf8)
    switch fixture.provider {
    case "YAHOO":
      if let result = try parseYahooLatestQuote(body, currency: fixture.currency!) {
        actual = [result]
      }
    case "ALPHAVANTAGE":
      if let result = try parseAlphaVantageLatestQuote(body) { actual = [result] }
    case "BINANCE":
      let rows = try JSONSerialization.jsonObject(with: body) as! [[Any]]
      for row in rows {
        if let result = try parseBinanceQuotes(JSONSerialization.data(withJSONObject: [row]))
          .latestQuote
        {
          actual.append(result)
        }
      }
    case "GENERIC-JSON":
      let root = try JSONSerialization.jsonObject(with: body) as! [String: Any]
      let rows = root["rows"] as! [[String: Any]]
      var properties = [
        "GENERIC-JSON-DATE": fixture.datePath!, "GENERIC-JSON-CLOSE": fixture.closePath!,
      ]
      properties["GENERIC-JSON-HIGH"] = fixture.highPath
      properties["GENERIC-JSON-LOW"] = fixture.lowPath
      properties["GENERIC-JSON-VOLUME"] = fixture.volumePath
      properties["GENERIC-JSON-FACTOR"] = fixture.factor
      for row in rows {
        if let result = try parseJSONQuotes(
          JSONSerialization.data(withJSONObject: ["rows": [row]]),
          properties: properties
        ).latestQuote {
          actual.append(result)
        }
      }
    default: throw CheckFailure(description: "Unbekannter Originalprovider")
    }
    guard actual.count == expected.quotes.count else {
      throw CheckFailure(description: "Provider liefert andere Zeilenanzahl: \(fixture.id)")
    }
    for (received, row) in zip(actual, expected.quotes) {
      let details = LatestQuoteDetails(
        high: row.high == "-1" ? nil : quoteString(row.high),
        low: row.low == "-1" ? nil : quoteString(row.low),
        volume: row.volume == "-1" ? nil : row.volume)
      try check(
        received.price == Price(date: row.date, value: quoteString(row.value))
          && received.details == details,
        "Aktueller Kurs und sämtliche Metadaten entsprechen PP-Originalparser: \(fixture.id)")
    }
  }
  return count
}
