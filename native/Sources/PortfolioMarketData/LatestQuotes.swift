import CoreFoundation
import Foundation
import PortfolioCore

/// Latest prices are a separate PP record. Downloading one never changes history.
public struct LatestQuote: Sendable, Equatable {
  public var price: Price
  public var details: LatestQuoteDetails
  public var source: String
  /// Transient fetch diagnostics, never persisted as price metadata.
  public var warnings: [String]
  public init(price: Price, details: LatestQuoteDetails = .init(), source: String, warnings: [String] = []) {
    self.price = price
    self.details = details
    self.source = source
    self.warnings = warnings
  }
}

public func latestQuoteFeed(for security: Security) -> String {
  let latest = security.latestFeed?.trimmingCharacters(in: .whitespacesAndNewlines)
  return latest?.isEmpty == false ? latest! : (security.feed ?? "MANUAL")
}

private func ppEuropeanSymbol(_ ticker: String) -> Bool {
  let exchanges: Set<String> = [
    "AS", "AT", "BD", "BE", "BR", "CO", "DE", "DU", "F", "HA", "HE", "HM", "IR", "IS", "L", "LS",
    "MC", "ME", "MI", "MU", "OL", "PA", "PR", "RG", "SC", "ST", "SW", "SX", "TG", "TL", "VI", "VS",
    "WA",
  ]
  guard let dot = ticker.lastIndex(of: "."), dot != ticker.startIndex else { return false }
  return exchanges.contains(String(ticker[ticker.index(after: dot)...]))
}

public func canRequestLatestQuote(for security: Security) -> Bool {
  let configured = configuredLatestSecurity(for: security)
  let feed = configured.feed ?? "MANUAL"
  return !["MANUAL", "ECBSDW", "EUROSTATHICP"].contains(feed)
    && !(feed == "PP" && ppEuropeanSymbol(configured.ticker ?? ""))
}

/// PP applies the latest ticker to a fetch copy, never to the stored security.
public func configuredLatestSecurity(for security: Security) -> Security {
  var copy = security
  copy.feed = latestQuoteFeed(for: security)
  if let ticker = security.feedProperties?["TICKER-SYMBOL-LATEST"], !ticker.isEmpty {
    copy.ticker = ticker
  }
  if security.latestFeed?.isEmpty == false {
    copy.feedUrl = security.latestFeedURL
    if copy.feed == "GENERIC-JSON" {
      var properties = copy.feedProperties ?? [:]
      for name in [
        "DATE", "CLOSE", "HIGH", "LOW", "VOLUME", "FACTOR", "DATE-FORMAT", "DATE-LOCALE",
        "DATE-TIMEZONE",
      ] {
        properties["GENERIC-JSON-" + name] = properties["GENERIC-JSON-" + name + "-LATEST"]
      }
      copy.feedProperties = properties
    }
  }
  return copy
}

@discardableResult public func mergeDownloadedLatestQuote(
  _ result: LatestQuote?, snapshot: Security, into current: inout Security
) throws -> Bool {
  guard let result else { return false }
  guard current.id == snapshot.id, current.currency == snapshot.currency,
    current.ticker == snapshot.ticker, current.feed == snapshot.feed,
    current.feedUrl == snapshot.feedUrl, current.latestFeed == snapshot.latestFeed,
    current.latestFeedURL == snapshot.latestFeedURL,
    current.feedProperties == snapshot.feedProperties
  else { throw MarketDataError.invalid("Die Kurskonfiguration wurde während des Abrufs geändert.") }
  guard current.latest == snapshot.latest, current.latestDetails == snapshot.latestDetails else {
    throw MarketDataError.invalid(
      "Der aktuelle Kurs wurde während des Abrufs bearbeitet. Bitte erneut aktualisieren.")
  }
  let changed = current.latest != result.price || current.latestDetails != result.details
  current.latest = result.price
  current.latestDetails = result.details
  return changed
}

func quoteDecimal(_ value: Any?) -> Decimal? {
  let text: String
  if let string = value as? String {
    text = string
  } else if let number = value as? NSNumber {
    guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
    text = number.stringValue
  } else {
    return nil
  }
  guard
    text.range(of: "^-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$", options: .regularExpression)
      != nil,
    let number = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), !number.isNaN
  else { return nil }
  return number
}

func quoteValue(_ value: Any?, divisor: Decimal = 1) -> String? {
  guard let parsed = quoteDecimal(value), parsed >= 0, divisor > 0 else { return nil }
  var number = parsed / divisor
  var rounded = Decimal()
  NSDecimalRound(&rounded, &number, 8, .plain)
  guard rounded * 100_000_000 <= Decimal(Int64.max) else { return nil }
  return NSDecimalNumber(decimal: rounded).stringValue
}

func yahooCurrenciesCompatible(_ quoted: String, _ currency: String) -> Bool {
  quoted == currency || (["GBp", "GBX"].contains(quoted) && ["GBP", "GBX"].contains(currency))
    || (quoted == "GBP" && currency == "GBX")
}

func yahooQuoteValue(_ raw: Any?, quoted: String, currency: String) -> String? {
  if raw is NSNull, ["GBp", "GBX"].contains(quoted), currency == "GBP" {
    // PP parses explicit null as -1, then performs integer division by 100.
    return "0"
  }
  guard let value = quoteValue(raw), let decimal = Decimal(string: value) else { return nil }
  var scaled = decimal * 100_000_000
  if ["GBp", "GBX"].contains(quoted) && currency == "GBP" {
    var quotient = scaled / 100
    NSDecimalRound(&scaled, &quotient, 0, .down)
  } else if quoted == "GBP" && currency == "GBX" {
    scaled *= 100
  }
  guard scaled <= Decimal(Int64.max) else { return nil }
  return NSDecimalNumber(decimal: scaled / 100_000_000).stringValue
}

func quoteVolume(_ value: Any?, truncate: Bool = false) -> String? {
  guard var number = quoteDecimal(value), number >= 0, number <= Decimal(Int64.max) else {
    return nil
  }
  var integer = Decimal()
  NSDecimalRound(&integer, &number, 0, .down)
  guard truncate || integer == number else { return nil }
  return NSDecimalNumber(decimal: integer).stringValue
}

// PP's Binance/Kraken adapters use YahooHelper.asNumber (Java intValue).
func legacyQuoteVolume(_ value: Any?) -> String? {
  guard let text = quoteVolume(value, truncate: true), let integer = Int64(text) else { return nil }
  let volume = Int32(truncatingIfNeeded: integer)
  return volume == -1 ? nil : String(volume)
}

func quoteDay(_ time: Double, timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!) -> String {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = timeZone
  format.dateFormat = "yyyy-MM-dd"
  return format.string(from: Date(timeIntervalSince1970: time))
}

public func parseYahooLatestQuote(_ data: Data, currency: String) throws -> LatestQuote? {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let chart = root["chart"] as? [String: Any],
    let result = (chart["result"] as? [[String: Any]])?.first,
    let meta = result["meta"] as? [String: Any], let quoted = meta["currency"] as? String
  else { throw MarketDataError.invalid("Yahoo hat keinen lesbaren aktuellen Kurs geliefert.") }
  guard yahooCurrenciesCompatible(quoted, currency) else {
    throw MarketDataError.invalid("Yahoo liefert \(quoted), das Wertpapier erwartet \(currency).")
  }
  guard let time = quoteDecimal(meta["regularMarketTime"]),
    let value = yahooQuoteValue(meta["regularMarketPrice"], quoted: quoted, currency: currency),
    Decimal(string: value)! > 0
  else { return nil }
  let zone =
    (meta["exchangeTimezoneName"] as? String).flatMap(TimeZone.init(identifier:))
    ?? TimeZone(secondsFromGMT: 0)!
  return LatestQuote(
    price: Price(
      date: quoteDay(NSDecimalNumber(decimal: time).doubleValue, timeZone: zone), value: value),
    details: .init(
      high: yahooQuoteValue(meta["regularMarketDayHigh"], quoted: quoted, currency: currency),
      low: yahooQuoteValue(meta["regularMarketDayLow"], quoted: quoted, currency: currency),
      volume: quoteVolume(meta["regularMarketVolume"])), source: "Yahoo Finance")
}

public func parsePPLatestQuote(_ data: Data) throws -> LatestQuote? {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
    throw MarketDataError.invalid("Der PP-Kursdienst hat keinen lesbaren aktuellen Kurs geliefert.")
  }
  guard let time = quoteDecimal(root["t"]), let value = quoteValue(root["c"]),
    Decimal(string: value)! > 0
  else { return nil }
  return LatestQuote(
    price: Price(date: quoteDay(NSDecimalNumber(decimal: time).doubleValue), value: value),
    details: .init(high: quoteValue(root["h"]), low: quoteValue(root["l"])),
    source: "Portfolio Performance")
}

public func parseTwelveDataLatestQuote(_ data: Data, date: String) throws -> LatestQuote? {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    root["status"] as? String != "error"
  else {
    throw MarketDataError.invalid("Twelve Data hat die aktuelle Kursanfrage abgelehnt.")
  }
  guard let value = quoteValue(root["price"]), Decimal(string: value)! > 0 else { return nil }
  return LatestQuote(price: Price(date: date, value: value), source: "Twelve Data")
}

/// Fixed-host request. Provider keys and bearer tokens never follow redirects.
func latestResponse(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.httpCookieStorage = nil
  let session = URLSession(
    configuration: configuration, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  var request = URLRequest(url: url)
  request.timeoutInterval = 35
  headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
  let data: Data
  let response: URLResponse
  do {
    (data, response) = try await boundedResponse(
      for: request, session: session, limit: 20 * 1024 * 1024)
  } catch is CancellationError { throw CancellationError() } catch {
    throw MarketDataError.invalid("Der aktuelle Kurs konnte nicht abgerufen werden.")
  }
  guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
    throw MarketDataError.invalid(
      "Der Anbieter hat die aktuelle Kursanfrage abgelehnt. Bitte Zugang und Abruflimit prüfen.")
  }
  return data
}

public func downloadLatestQuote(
  for security: Security, ppAccessToken: String? = nil, apiKey: String? = nil
) async throws -> LatestQuote? {
  let configured = configuredLatestSecurity(for: security)
  let feed = configured.feed ?? "MANUAL"
  // These feeds explicitly do not expose a separate latest price in PP.
  guard canRequestLatestQuote(for: security) else { return nil }
  if feed == "GENERIC_HTML_TABLE" || feed == "GENERIC-JSON" {
    return try await downloadGenericLatestQuote(for: configured,
      format: feed == "GENERIC_HTML_TABLE" ? .html : .json)
  }
  if ["FINNHUB-CANDLE", "QUANDL-DATASETS"].contains(feed) {
    return try await downloadDatasetLatestQuote(for: configured, apiKey: apiKey)
  }
  let today = quoteDay(Date().timeIntervalSince1970, timeZone: .current)
  if ["YAHOO", "YAHOO-ADJUSTEDCLOSE", "PP", "TWELVEDATA", "ALPHAVANTAGE"].contains(feed) {
    guard let ticker = configured.ticker, !ticker.isEmpty else {
      throw MarketDataError.invalid("Für den aktuellen Kurs fehlt das Tickersymbol.")
    }
    if feed == "YAHOO" || feed == "YAHOO-ADJUSTEDCLOSE" {
      var url = URLComponents(string: "https://query1.finance.yahoo.com")!
      url.path = "/v8/finance/chart/" + ticker
      return try parseYahooLatestQuote(
        try await latestResponse(
          url.url!,
          headers: ["User-Agent": "Mozilla/5.0 Vermoegen/0.1"]), currency: security.currency)
    }
    if feed == "PP" {
      // PP only supplies this endpoint for US equities; EU quotes remain historical.
      let authenticated = ppQuoteRequiresAuthentication(ticker)
      guard !authenticated || ppAccessToken != nil else {
        throw MarketDataError.invalid(
          "Bitte unter Einstellungen mit der Portfolio Performance ID anmelden.")
      }
      var url = URLComponents(
        string: PPOAuth.resource + (authenticated ? "/v1/quote/us" : "/sample/v1/quote/us"))!
      url.queryItems = [.init(name: "symbol", value: ticker)]
      let headers = authenticated ? ["Authorization": "Bearer " + ppAccessToken!] : [:]
      return try parsePPLatestQuote(try await latestResponse(url.url!, headers: headers))
    }
    return try await downloadAPILatestQuote(for: configured, date: today, apiKey: apiKey)
  }
  let from: String
  if ["BINANCE", "BINANCEUSDSMFUTURE", "KRAKEN", "COINGECKO", "BITFINEX", "MEXC", "LEEWAY"].contains(feed) {
    from = today
  } else if feed == "SIFTING" {
    from = quoteDay(Date().addingTimeInterval(-7 * 86400).timeIntervalSince1970, timeZone: .current)
  } else if feed == "EODHISTORICALDATA" {
    from = quoteDay(Date().addingTimeInterval(-5 * 86400).timeIntervalSince1970, timeZone: .current)
  } else {
    from = configured.prices.last?.date ?? "2000-01-01"
  }
  let historical = try await downloadQuotes(for: configured, from: from, apiKey: apiKey)
  if let latest = historical.latestQuote { return latest }
  return historical.prices.max(by: { $0.date < $1.date }).map {
    LatestQuote(price: $0, source: historical.source)
  }
}
