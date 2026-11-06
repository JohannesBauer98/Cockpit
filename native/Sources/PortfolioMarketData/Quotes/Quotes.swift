import Foundation
import PortfolioCore

public struct QuoteResult: Sendable {
  public var prices: [Price]
  public var warnings: [String]
  public var source: String
  public var historicalDataIdentity: String?
  public var latestQuote: LatestQuote?
  public init(
    prices: [Price], warnings: [String] = [], source: String,
    historicalDataIdentity: String? = nil, latestQuote: LatestQuote? = nil
  ) {
    self.prices = prices
    self.warnings = warnings
    self.source = source
    self.historicalDataIdentity = historicalDataIdentity
    self.latestQuote = latestQuote
  }
}

private func number(_ value: Any?) -> Decimal? {
  if let string = value as? String {
    return Decimal(string: string, locale: Locale(identifier: "en_US_POSIX"))
  }
  if let value = value as? NSNumber {
    return Decimal(string: value.stringValue, locale: Locale(identifier: "en_US_POSIX"))
  }
  return nil
}
private func priceString(_ value: Decimal) -> String {
  var input = value
  var output = Decimal()
  NSDecimalRound(&output, &input, 8, .plain)
  return NSDecimalNumber(decimal: output).stringValue
}
private func dateString(_ seconds: Double, timezone: String = "UTC") -> String {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(identifier: timezone) ?? TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  return format.string(from: Date(timeIntervalSince1970: seconds))
}
private func normalized(_ rows: [Price]) throws -> [Price] {
  var byDate: [String: Price] = [:]
  for row in rows {
    guard let value = Decimal(string: row.value), value > 0 else { continue }
    byDate[row.date] = row
  }
  guard !byDate.isEmpty else {
    throw MarketDataError.invalid("Der Kursanbieter hat keine gültigen Kurse geliefert.")
  }
  return byDate.values.sorted { $0.date < $1.date }
}
public func parseYahooQuotes(_ data: Data, currency: String, adjusted: Bool = false) throws
  -> QuoteResult
{
  guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let chart = json["chart"] as? [String: Any],
    let result = (chart["result"] as? [[String: Any]])?.first,
    let meta = result["meta"] as? [String: Any], let quoteCurrency = meta["currency"] as? String,
    let timestamps = result["timestamp"] as? [NSNumber],
    let indicators = result["indicators"] as? [String: Any]
  else { throw MarketDataError.invalid("Yahoo hat kein lesbares Kursergebnis geliefert.") }
  guard yahooCurrenciesCompatible(quoteCurrency, currency) else {
    throw MarketDataError.invalid(
      "Yahoo liefert \(quoteCurrency), das Wertpapier erwartet \(currency).")
  }
  let rows =
    adjusted
    ? (indicators["adjclose"] as? [[String: Any]])?.first?["adjclose"] as? [Any]
    : (indicators["quote"] as? [[String: Any]])?.first?["close"] as? [Any]
  guard let rows, rows.count == timestamps.count else {
    throw MarketDataError.invalid("Yahoo-Kursreihe ist unvollständig.")
  }
  let timezone = meta["exchangeTimezoneName"] as? String ?? "UTC"
  let prices = zip(timestamps, rows).compactMap { time, close -> Price? in
    guard let value = yahooQuoteValue(close, quoted: quoteCurrency, currency: currency) else {
      return nil
    }
    return Price(
      date: dateString(time.doubleValue, timezone: timezone),
      value: value)
  }
  return QuoteResult(
    prices: try normalized(prices), source: adjusted ? "Yahoo Adjusted Close" : "Yahoo Finance")
}
public func parseKrakenQuotes(_ data: Data, pair: String) throws -> QuoteResult {
  guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let errors = json["error"] as? [String], errors.isEmpty,
    let result = json["result"] as? [String: Any]
  else { throw MarketDataError.invalid("Kraken hat kein gültiges Kursergebnis geliefert.") }
  let series =
    result[pair] as? [[Any]]
    ?? result.filter { $0.key != "last" }.values.compactMap { $0 as? [[Any]] }.first
  guard let series else {
    throw MarketDataError.invalid("Kraken-Währungspaar wurde nicht gefunden.")
  }
  if series.isEmpty { return QuoteResult(prices: [], source: "Kraken") }
  let prices = series.compactMap { row -> Price? in
    guard row.count >= 5, let time = number(row[0]), let close = number(row[4]) else { return nil }
    return Price(
      date: dateString(NSDecimalNumber(decimal: time).doubleValue), value: priceString(close))
  }
  let normalizedPrices = try normalized(prices)
  var latest: LatestQuote?
  if let price = normalizedPrices.last,
    let row = series.last(where: { row in
      row.count >= 7
        && number(row[0]).map {
          dateString(NSDecimalNumber(decimal: $0).doubleValue) == price.date
        } == true
    })
  {
    latest = LatestQuote(
      price: price,
      details: .init(
        high: quoteValue(row[2]), low: quoteValue(row[3]),
        volume: legacyQuoteVolume(row[6])), source: "Kraken")
  }
  return QuoteResult(
    prices: normalizedPrices,
    warnings: ["Kraken stellt über diese Schnittstelle höchstens 720 Tageskerzen bereit."],
    source: "Kraken", latestQuote: latest)
}
public func parseCoinGeckoQuotes(_ data: Data, timeZone: TimeZone = .current) throws -> QuoteResult
{
  guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let series = json["prices"] as? [[Any]]
  else { throw MarketDataError.invalid("CoinGecko hat kein gültiges Kursergebnis geliefert.") }
  let prices = series.compactMap { row -> Price? in
    guard row.count == 2, let time = number(row[0]) else { return nil }
    let close = row[1] is NSNull ? Decimal(0) : number(row[1])
    guard let close else { return nil }
    let seconds = NSDecimalNumber(decimal: time).doubleValue / 1000
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    let date = Date(timeIntervalSince1970: seconds)
    let parts = utc.dateComponents([.hour, .minute, .second], from: date)
    // CoinGecko labels a closing price with midnight on the following day.
    // PP ignores milliseconds in this check; non-midnight observations use local time.
    let day =
      parts.hour == 0 && parts.minute == 0 && parts.second == 0
      ? dateString(seconds - 86400) : dateString(seconds, timezone: timeZone.identifier)
    return Price(date: day, value: priceString(close))
  }
  let ordered = Dictionary(prices.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
    .values.sorted { $0.date < $1.date }
  guard !ordered.isEmpty else {
    throw MarketDataError.invalid("CoinGecko liefert keine Kursdaten.")
  }
  return QuoteResult(
    prices: ordered,
    warnings: ["Der freie CoinGecko-Zugang begrenzt die Historie auf 365 Tage."],
    source: "CoinGecko")
}

public func downloadQuotes(
  for security: Security, from: String = "2000-01-01", coinGeckoKey: String? = nil,
  ppAccessToken: String? = nil, apiKey: String? = nil
) async throws -> QuoteResult {
  let feed = security.feed ?? "MANUAL"
  if feed == "PORTFOLIO-REPORT" {
    throw MarketDataError.invalid(
      "Portfolio Report wurde zum 20.11.2025 eingestellt. Bitte für dieses Wertpapier eine andere Kursquelle auswählen; vorhandene Kurse bleiben erhalten."
    )
  }
  if ["FINNHUB-CANDLE", "QUANDL-DATASETS"].contains(feed) {
    // The app's default initial date delegates to PP's provider-specific initial range:
    // ten years for Finnhub; the complete dataset for Quandl. Explicit dates remain supported.
    let initial = security.prices.isEmpty && from == "2000-01-01"
    return try await downloadDatasetQuotes(
      for: security, from: initial ? nil : from, apiKey: apiKey)
  }
  if feed == "LEEWAY" {
    return try await downloadLeewayQuotes(for: security, from: from, apiKey: apiKey)
  }
  if feed == "SIFTING" {
    return try await downloadSiftingQuotes(for: security, from: from, apiKey: apiKey)
  }
  if feed == "CREDITSUISSE_HTML_TABLE" {
    return try await downloadCreditSuisseQuotes(for: security)
  }
  if feed == "AMFIINDIA" { return try await downloadAMFIQuotes(for: security) }
  if feed == "GENERIC_HTML_TABLE" { return try await downloadHTMLQuotes(for: security) }
  if feed == "GENERIC-JSON" { return try await downloadJSONQuotes(for: security) }
  if feed == "ECBSDW" { return try await downloadECBDataPortalQuotes(for: security) }
  if feed == "EUROSTATHICP" { return try await downloadEurostatQuotes(for: security) }
  if ["BITFINEX", "MEXC"].contains(feed) {
    return try await downloadExchangeQuotes(for: security, from: from)
  }
  if ["BINANCE", "BINANCEUSDSMFUTURE", "MFAPI"].contains(feed) {
    return try await downloadPublicQuotes(for: security, from: from)
  }
  if ["ALPHAVANTAGE", "EODHISTORICALDATA", "TWELVEDATA"].contains(feed) {
    return try await downloadAPIQuotes(for: security, from: from, apiKey: apiKey)
  }
  if feed == "PP" {
    return try await downloadPPQuotes(for: security, from: from, accessToken: ppAccessToken)
  }
  guard let ticker = security.ticker, !ticker.isEmpty else {
    throw MarketDataError.invalid("Für den Kursabruf fehlt das Tickersymbol.")
  }
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = TimeZone(secondsFromGMT: 0)
  formatter.dateFormat = "yyyy-MM-dd"
  guard let start = formatter.date(from: from) else {
    throw MarketDataError.invalid("Ungültiger Beginn der Kurshistorie.")
  }
  var components: URLComponents
  var headers: [String: String] = [:]
  switch feed {
  case "YAHOO", "YAHOO-ADJUSTEDCLOSE":
    components = URLComponents(string: "https://query1.finance.yahoo.com")!
    components.path = "/v8/finance/chart/\(ticker)"
    components.queryItems = [
      URLQueryItem(name: "period1", value: String(Int(start.timeIntervalSince1970))),
      URLQueryItem(name: "period2", value: String(Int(Date().timeIntervalSince1970))),
      URLQueryItem(name: "interval", value: "1d"),
    ]
    headers["User-Agent"] = "Mozilla/5.0 Vermoegen/0.1"
  case "KRAKEN":
    components = URLComponents(string: "https://api.kraken.com/0/public/OHLC")!
    components.queryItems = [
      URLQueryItem(name: "pair", value: ticker),
      URLQueryItem(name: "since", value: String(Int(start.timeIntervalSince1970))),
      URLQueryItem(name: "interval", value: "1440"),
    ]
  case "COINGECKO":
    let coinId =
      security.feedProperties?["COINGECKOCOINID"]
      ?? [
        "btc": "bitcoin", "eth": "ethereum", "dot": "polkadot", "sol": "solana", "dfi": "defichain",
      ][ticker.lowercased()]
    guard let coinId else {
      throw MarketDataError.invalid("Bitte die eindeutige CoinGecko-Coin-ID hinterlegen.")
    }
    components = URLComponents(string: "https://api.coingecko.com")!
    components.path = "/api/v3/coins/\(coinId)/market_chart"
    let days = min(365, max(1, Int(Date().timeIntervalSince(start) / 86400) + 1))
    components.queryItems = [
      URLQueryItem(name: "vs_currency", value: security.currency.lowercased()),
      URLQueryItem(name: "days", value: String(days)),
      URLQueryItem(name: "interval", value: "daily"),
    ]
    if let key = coinGeckoKey ?? apiKey { headers["x-cg-demo-api-key"] = key }
  case "MANUAL":
    throw MarketDataError.invalid("Für dieses Wertpapier werden Kurse manuell gepflegt.")
  default:
    throw MarketDataError.invalid(
      "Der Kursanbieter \(feed) ist noch nicht für den nativen Abruf implementiert.")
  }
  guard let url = components.url else {
    throw MarketDataError.invalid("Kursadresse konnte nicht erzeugt werden.")
  }
  var request = URLRequest(url: url)
  request.timeoutInterval = 35
  headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
  let session = URLSession(
    configuration: .ephemeral, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
    throw MarketDataError.invalid(
      "Der Kursanbieter ist momentan nicht erreichbar oder begrenzt Anfragen.")
  }
  guard data.count < 20 * 1024 * 1024 else {
    throw MarketDataError.invalid("Die Kursantwort ist zu groß.")
  }
  switch feed {
  case "KRAKEN": return try parseKrakenQuotes(data, pair: ticker)
  case "COINGECKO": return try parseCoinGeckoQuotes(data)
  default:
    return try parseYahooQuotes(
      data, currency: security.currency, adjusted: feed == "YAHOO-ADJUSTEDCLOSE")
  }
}
