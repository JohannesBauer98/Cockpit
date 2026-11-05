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
  return 24
}
