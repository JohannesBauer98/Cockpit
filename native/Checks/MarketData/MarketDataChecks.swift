import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

func runMarketDataChecks() throws -> Int {
  let ecb = Data(
    "<gesmes><Cube><Cube time=\"2026-01-02\"><Cube currency=\"USD\" rate=\"1.23456\"/><Cube currency=\"CHF\" rate=\"0.91\"/></Cube></Cube></gesmes>"
      .utf8)
  let rates = try parseECBRates(ecb, currencies: ["USD"])
  try require(
    rates.count == 1 && rates[0].rate == "1.23456" && rates[0].baseCurrency == "EUR",
    "EZB-Richtung und Dezimalpräzision")
  let yahoo = Data(
    #"{"chart":{"result":[{"meta":{"currency":"GBp","exchangeTimezoneName":"Europe/London"},"timestamp":[1735812000,1735898400],"indicators":{"quote":[{"close":[1234.56789,null]}]}}]}}"#
      .utf8)
  let quotes = try parseYahooQuotes(yahoo, currency: "GBP")
  try require(
    quotes.prices.count == 1 && quotes.prices[0].value == "12.3456789",
    "Yahoo-Pence werden in GBP umgerechnet; fehlende Kurse werden ausgelassen")
  var rejected = false
  do { _ = try parseYahooQuotes(yahoo, currency: "EUR") } catch { rejected = true }
  try require(rejected, "Währungsfehler überschreibt keine Kurse")
  let kraken = Data(
    #"{"error":[],"result":{"XXBTZEUR":[[1735812000,"1","2","1","98765.4321","1","0.5",1]],"last":1735812000}}"#
      .utf8)
  try require(
    try parseKrakenQuotes(kraken, pair: "XBTEUR").prices[0].value == "98765.4321",
    "Kraken-Alias und Schlusskursfeld")
  let krakenQuotes = try parseKrakenQuotes(kraken, pair: "XXBTZEUR")
  try require(
    krakenQuotes.warnings.isEmpty,
    "Successful Kraken updates do not report the provider history limit as a warning")
  let krakenSecurity = Security(
    id: "kraken-history", name: "Bitcoin EUR", currency: "EUR", ticker: "XXBTZEUR",
    feed: "KRAKEN", prices: [.init(date: "2016-01-01", value: "400")])
  var updatedKraken = krakenSecurity
  try mergeDownloadedQuotes(
    krakenQuotes, snapshot: krakenSecurity, into: &updatedKraken, today: "2025-01-02")
  try require(
    updatedKraken.prices == [
      .init(date: "2016-01-01", value: "400"),
      .init(date: "2025-01-02", value: "98765.4321"),
    ],
    "Kraken updates preserve stored history from 2016 and add the returned prices")
  rejected = false
  do {
    _ = try parseKrakenQuotes(
      Data(#"{"error":["EQuery:Unknown asset pair"],"result":{}}"#.utf8), pair: "XXBTZEUR")
  } catch { rejected = true }
  try require(rejected, "Actual Kraken provider errors remain visible")
  let coin = Data(#"{"prices":[[1735812000000,123.45678901]]}"#.utf8)
  try require(
    try parseCoinGeckoQuotes(coin).prices[0].value == "123.45678901",
    "CoinGecko-Millisekunden und Kurspräzision")
  let html = Data(
    "<html><table><tr><th>Datum</th><th>Eröffnung</th><th>Schlusskurs</th></tr><tr><td>02.01.2026</td><td>1.200,00</td><td>1.234,56789</td></tr></table></html>"
      .utf8)
  let table = try parseHTMLQuotes(html)
  try require(
    table.prices[0].date == "2026-01-02" && table.prices[0].value == "1234.56789",
    "HTML-Kurse wählen die Schlusskursspalte und deutsche Dezimalwerte")
  rejected = false
  do {
    _ = try parseHTMLQuotes(
      Data("<table><tr><td>2026-01-02</td><td>100</td><td>120</td></tr></table>".utf8))
  } catch { rejected = true }
  try require(rejected, "Mehrdeutige Kursspalten werden abgewiesen")
  let pp = Data(#"{"s":"ok","t":[1735812000,1735898400],"c":[123.45678901,null]}"#.utf8)
  try require(
    try parsePPQuotes(pp).prices == [.init(date: "2025-01-02", value: "123.45678901")],
    "PP-Schlusskurse erhalten acht Dezimalstellen und überspringen fehlende Werte")
  try require(
    try parsePPQuotes(Data(#"{"s":"no_data"}"#.utf8)).prices.isEmpty,
    "PP no_data wird nicht als Kurs null gespeichert")
  rejected = false
  do { _ = try parsePPQuotes(Data(#"{"s":"ok","t":[1735812000],"c":[]}"#.utf8)) } catch {
    rejected = true
  }
  try require(rejected, "Unvollständige PP-Kursarrays werden abgewiesen")
  try require(
    !ppQuoteRequiresAuthentication("AMZN") && ppQuoteRequiresAuthentication("AAPL"),
    "PP-Beispielwerte werden vom authentifizierten Endpoint unterschieden")
  // RFC 7636 Appendix B: independent S256 test vector.
  try require(
    PPOAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
      == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "PKCE-S256 entspricht dem RFC-Referenzwert")
  let authURL = PPOAuth.authorizationURL(
    redirect: "http://localhost:49968/success", state: "expected+state", verifier: "verifier")
  let authItems = URLComponents(url: authURL, resolvingAgainstBaseURL: false)!.queryItems!
  try require(
    authURL.scheme == "https" && authURL.host == "accounts.portfolio-performance.info"
      && authItems.contains { $0.name == "state" && $0.value == "expected+state" },
    "OAuth verwendet den offiziellen Host und erhält den Zustand beim URL-Encoding")
  try require(
    try PPOAuth.callbackCode(
      target: "/success?code=token%2Bvalue&state=expected", state: "expected") == "token+value",
    "OAuth-Rückruf dekodiert den Code nach erfolgreichem State-Abgleich")
  for invalid in [
    "/success?code=a&state=wrong", "/success?code=a&state=expected&state=expected",
    "/wrong?code=a&state=expected", "/success?error=access_denied&state=expected",
    "/success?code=a&state=expected&error=x&error=y",
    "/success?code=a&state=expected&error",
  ] {
    rejected = false
    do { _ = try PPOAuth.callbackCode(target: invalid, state: "expected") } catch {
      rejected = true
    }
    try require(rejected, "OAuth weist fremde, doppelte und abgelehnte Rückrufe ab")
  }
  try require(
    String(data: PPOAuth.formBody(["token": "a+b&c=d e"]), encoding: .utf8)
      == "token=a%2Bb%26c%3Dd%20e", "OAuth-Formular kodiert Token-Sonderzeichen verlustfrei")
  let source = Security(
    id: "quote", name: "Quote", currency: "EUR", ticker: "TEST", feed: "YAHOO",
    prices: [.init(date: "2025-01-02", value: "100")])
  let incoming = QuoteResult(
    prices: [.init(date: "2025-01-02", value: "101"), .init(date: "2025-01-03", value: "102")],
    source: "Test")
  var current = source
  current.name = "Neuer Name"
  try mergeDownloadedQuotes(incoming, snapshot: source, into: &current)
  try require(
    current.name == "Neuer Name" && current.prices.count == 2,
    "Kursabruf erhält zwischenzeitliche Metadatenänderungen")
  var edited = source
  edited.prices[0].value = "120"
  rejected = false
  do { try mergeDownloadedQuotes(incoming, snapshot: source, into: &edited) } catch {
    rejected = true
  }
  try require(
    rejected && edited.prices.count == 1 && edited.prices[0].value == "120",
    "Kursabruf überschreibt keine manuelle Kursänderung und bleibt atomar")
  edited = source
  edited.feedUrl = "https://example.org/new-source"
  rejected = false
  do { try mergeDownloadedQuotes(incoming, snapshot: source, into: &edited) } catch {
    rejected = true
  }
  try require(
    rejected && edited.prices == source.prices, "Veraltete Kursquelle wird vor Übernahme abgewiesen"
  )
  let json = Data(
    #"{"data":[{"date":"2020-04-12","close":"123.88"},{"date":"2020-04-13","close":124.123}]}"#.utf8
  )
  let paths = ["GENERIC-JSON-DATE": "$.data[*].date", "GENERIC-JSON-CLOSE": "$.data[*].close"]
  let jsonPrices = try parseJSONQuotes(json, properties: paths)
  try require(
    jsonPrices.prices == [
      .init(date: "2020-04-12", value: "123.88"), .init(date: "2020-04-13", value: "124.123"),
    ], "JSON-Basisfall entspricht dem PP-0.90.0-Test testSimpleExtractionWithStrings")
  let quotedPaths = [
    "GENERIC-JSON-DATE": "$['data'][*]['date']", "GENERIC-JSON-CLOSE": "$['data'][*]['close']",
    "GENERIC-JSON-FACTOR": "0.01",
  ]
  try require(
    try parseJSONQuotes(json, properties: quotedPaths).prices[0].value == "1.2388",
    "JSON-Feldnamen in Klammern und Kursfaktor")
  let custom = Data(
    #"{"data":[{"date":20200412,"close":"123.88"},{"date":"20200413","close":"124.123"}]}"#.utf8)
  try require(
    try parseJSONQuotes(
      custom, properties: paths.merging(["GENERIC-JSON-DATE-FORMAT": "yyyyMMdd"]) { _, new in new }
    ).prices == jsonPrices.prices,
    "JSON-Sonderdatum entspricht dem PP-Test testSimpleExtractionDateFormat1")
  let epoch = Data(
    #"{"data":[{"date":1577836800000,"close":10},{"date":1577923200,"close":11},{"date":18264,"close":12}]}"#
      .utf8)
  try require(
    try parseJSONQuotes(epoch, properties: paths).prices.map(\.date) == [
      "2020-01-01", "2020-01-02", "2020-01-03",
    ], "JSON-Epochen erkennen Millisekunden, Sekunden und Tage")
  let missing = Data(
    #"{"data":[{"date":"2020-04-12"},{"date":"2020-04-13","close":124.123}]}"#.utf8)
  try require(
    try parseJSONQuotes(missing, properties: paths).prices == [
      .init(date: "2020-04-13", value: "124.123")
    ], "Fehlender JSON-Kurs verschiebt die Datumszuordnung nicht")
  let lastOnly = ["GENERIC-JSON-DATE": "$.data[-1].date", "GENERIC-JSON-CLOSE": "$.data[-1].close"]
  try require(
    try parseJSONQuotes(json, properties: lastOnly).prices.count == 1,
    "JSON unterstützt negative Array-Indizes")
  for invalidPath in ["$.data[?(@.close === 1)].date", "$..date", "$.data[0:2:2].date"] {
    rejected = false
    do {
      _ = try parseJSONQuotes(
        json, properties: paths.merging(["GENERIC-JSON-DATE": invalidPath]) { _, new in new })
    } catch { rejected = true }
    try require(rejected, "Komplexe JSON-Pfade werden ausdrücklich abgewiesen")
  }
  let mismatch = ["GENERIC-JSON-DATE": "$.data[*].date", "GENERIC-JSON-CLOSE": "$.data[0].close"]
  rejected = false
  do { _ = try parseJSONQuotes(json, properties: mismatch) } catch { rejected = true }
  try require(rejected, "JSON-Reihen unterschiedlicher Länge erzeugen keine falsche Kurszuordnung")
  let timezone = try parseJSONQuotes(
    json,
    properties: paths.merging(["GENERIC-JSON-DATE-TIMEZONE": "Europe/Berlin"]) { _, new in new },
    now: Date(timeIntervalSince1970: 1_793_836_800))
  try require(
    timezone.prices[0].date == "2020-04-13",
    "PP-Zeitzonenregel wendet den aktuellen Offset auf das lokale Tagesende an")
  let alpha = Data(
    "timestamp,open,high,low,close,volume\n2026-01-02,99,110,95,100.12345678,12345\n2026-01-01,90,100,80,99.1,5678\n"
      .utf8)
  try require(
    try parseAlphaVantageQuotes(alpha).prices == [
      .init(date: "2026-01-01", value: "99.1"), .init(date: "2026-01-02", value: "100.12345678"),
    ], "Alpha Vantage übernimmt Schlusskurse mit acht Nachkommastellen in Datumsreihenfolge")
  rejected = false
  do { _ = try parseAlphaVantageQuotes(Data(#"{"Information":"rate limit"}"#.utf8)) } catch {
    rejected = true
  }
  try require(rejected, "Alpha-Vantage-Kontingentmeldungen werden nicht als Kurse importiert")
  let eod = Data(
    #"[{"date":"2026-01-02","open":1,"high":3,"low":1,"close":2.3456789,"adjusted_close":1.5,"volume":100}]"#
      .utf8)
  try require(
    try parseEODQuotes(eod).prices == [.init(date: "2026-01-02", value: "2.3456789")],
    "EOD verwendet wie PP den unbereinigten Schlusskurs")
  // Binance's published kline example: opening epoch in milliseconds and close in column 4.
  let binance = Data(
    #"[[1499040000000,"0.01634790","0.80000000","0.01575800","0.01577100","148976.11427815",1499644799999,"2434.19055334",308, "1756.87402397", "28.46694368", "0"]]"#
      .utf8)
  try require(
    try parseBinanceQuotes(binance).prices == [.init(date: "2017-07-03", value: "0.015771")],
    "Binance verwendet UTC-Eröffnungsdatum und Schlusskurs der Kerze")
  let singleBinance = Data(
    #"[1499040000000,"0.01634790","0.80000000","0.01575800","0.01577100","148976.11427815"]"#.utf8)
  try require(
    try parseBinanceQuotes(singleBinance, futures: true).prices
      == parseBinanceQuotes(binance).prices,
    "Binance-Futures und einzelne PP-Kerzen verwenden dieselbe Kurskodierung")
  rejected = false
  do { _ = try parseBinanceQuotes(Data(#"{"code":-1121,"msg":"Invalid symbol."}"#.utf8)) } catch {
    rejected = true
  }
  try require(rejected, "Binance-API-Fehler werden nicht als Kursdaten übernommen")
  let fund = Data(
    #"{"meta":{"scheme_code":119551},"status":"SUCCESS","data":[{"date":"03-01-2026","nav":"105.12345"},{"date":"02-01-2026","nav":"104.98765"}]}"#
      .utf8)
  try require(
    try parseMFAPIQuotes(fund).prices == [
      .init(date: "2026-01-02", value: "104.98765"), .init(date: "2026-01-03", value: "105.12345"),
    ],
    "MFAPI übernimmt NAV und Tag-Monat-Jahr in aufsteigender Reihenfolge")
  let twelve = Data(
    #"{"meta":{"symbol":"AAPL","currency":"USD"},"values":[{"datetime":"2021-09-16","open":"148","close":"148.79000"},{"datetime":"2021-09-15","close":"149.03000"}],"status":"ok"}"#
      .utf8)
  try require(
    try parseTwelveDataQuotes(twelve, currency: "USD").prices == [
      .init(date: "2021-09-15", value: "149.03"), .init(date: "2021-09-16", value: "148.79"),
    ],
    "Twelve Data verwendet Tages-Schlusskurse und erhält Datumsreihenfolge")
  rejected = false
  do { _ = try parseTwelveDataQuotes(twelve, currency: "EUR") } catch { rejected = true }
  try require(
    rejected, "Abweichende Twelve-Data-Währung wird nicht still als andere Währung gespeichert")
  rejected = false
  do {
    _ = try parseTwelveDataQuotes(Data(#"{"status":"error","code":429,"message":"quota"}"#.utf8))
  } catch { rejected = true }
  try require(rejected, "Twelve-Data-Kontingentfehler erzeugt keine Kursdaten")
  struct MergeInput: Decodable { var existing: [Price]; var incoming: [Price] }
  struct MergeOracle: Decodable { var quotes: [Price]; var executionDate: String }
  let mergeInput = try JSONDecoder().decode(MergeInput.self,
    from: Data(contentsOf: ReferenceCase(id: "market/quote-merge").file("metadata/quote-merge.json")))
  let mergeOracle = try JSONDecoder().decode(MergeOracle.self,
    from: Data(contentsOf: ReferenceCase(id: "market/quote-merge").file("oracle/quote-merge")))
  func unscale(_ prices: [Price]) -> [Price] {
    prices.map { Price(date: $0.date,
      value: NSDecimalNumber(decimal: Decimal(string: $0.value)! / 100_000_000).stringValue) }
  }
  let oldHistory = Security(
    id: "history", name: "Historie", currency: "EUR", ticker: "TEST", feed: "YAHOO",
    prices: unscale(mergeInput.existing))
  var newHistory = oldHistory
  try mergeDownloadedQuotes(
    QuoteResult(prices: unscale(mergeInput.incoming), source: "Test"),
    snapshot: oldHistory, into: &newHistory, today: mergeOracle.executionDate)
  try require(
    newHistory.prices == unscale(mergeOracle.quotes),
    "Automatischer Kursabruf bewahrt alte Werte, ersetzt Nullen/letzten Tag und ignoriert Zukunftskurse wie PP"
  )
  return 49 + (try runECBQuoteChecks()) + (try runEurostatQuoteChecks()) + (try runLatestQuoteChecks())
}

struct MarketDataCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.providers"
  static func run() async throws -> Int { try runMarketDataChecks() }
}
