import Foundation
import PortfolioCore

/// Same daily close and UTC candle-open date used by PP's Binance adapters.
public func parseBinanceQuotes(_ data: Data, futures: Bool = false) throws -> QuoteResult {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [Any] else {
    throw MarketDataError.invalid("Binance hat keine Tageskurse geliefert.")
  }
  if root.isEmpty {
    return QuoteResult(prices: [], source: futures ? "Binance USDs-M Futures" : "Binance Spot")
  }
  let rows: [Any] = root.first is [Any] ? root : [root]
  var result = try parseProviderJSONQuotes(
    JSONSerialization.data(withJSONObject: rows),
    properties: ["GENERIC-JSON-DATE": "$[*][0]", "GENERIC-JSON-CLOSE": "$[*][4]"])
  result.source = futures ? "Binance USDs-M Futures" : "Binance Spot"
  if let price = result.prices.last,
    let row = rows.compactMap({ $0 as? [Any] }).last(where: { row in
      row.count >= 6
        && quoteDecimal(row[0]).map {
          quoteDay(NSDecimalNumber(decimal: $0).doubleValue / 1000) == price.date
        } == true
    })
  {
    result.latestQuote = LatestQuote(
      price: price,
      details: .init(
        high: quoteValue(row[2]), low: quoteValue(row[3]),
        volume: legacyQuoteVolume(row[5])), source: result.source)
  }
  return result
}

public func parseMFAPIQuotes(_ data: Data) throws -> QuoteResult {
  var result = try parseProviderJSONQuotes(
    data,
    properties: [
      "GENERIC-JSON-DATE": "$.data[*].date", "GENERIC-JSON-CLOSE": "$.data[*].nav",
      "GENERIC-JSON-DATE-FORMAT": "dd-MM-yyyy",
    ])
  result.source = "MFAPI India"
  result.latestQuote?.source = result.source
  return result
}

public func downloadPublicQuotes(for security: Security, from: String) async throws -> QuoteResult {
  let feed = security.feed ?? ""
  let isFund = feed == "MFAPI"
  let futures = feed == "BINANCEUSDSMFUTURE"
  var components: URLComponents
  let limit = futures ? 1500 : 1000
  if isFund {
    guard security.currency == "INR" else {
      throw MarketDataError.invalid(
        "MFAPI liefert Fondspreise in INR. Bitte die Wertpapierwährung prüfen.")
    }
    guard let scheme = security.feedProperties?["SCHEMECODE"],
      scheme.range(of: "^[0-9]+$", options: .regularExpression) != nil
    else {
      throw MarketDataError.invalid("Für MFAPI fehlt ein gültiger Scheme Code.")
    }
    components = URLComponents(string: "https://api.mfapi.in")!
    components.path = "/mf/" + scheme
  } else {
    guard ["BINANCE", "BINANCEUSDSMFUTURE"].contains(feed),
      let ticker = security.ticker,
      ticker.range(of: "^[A-Z0-9_]+$", options: .regularExpression) != nil
    else { throw MarketDataError.invalid("Für Binance fehlt ein gültiges Handelspaar.") }
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(secondsFromGMT: 0)
    format.dateFormat = "yyyy-MM-dd"
    format.isLenient = false
    guard let requested = format.date(from: from), format.string(from: requested) == from else {
      throw MarketDataError.invalid("Ungültiger Beginn der Binance-Kurshistorie.")
    }
    // PP starts a newly configured instrument with the provider's latest window.
    let start =
      security.prices.isEmpty
      ? max(requested, Date().addingTimeInterval(-Double(limit - 1) * 86400)) : requested
    let day = format.date(from: format.string(from: start))!
    components = URLComponents(
      string: futures ? "https://fapi.binance.com" : "https://api.binance.com")!
    components.path = futures ? "/fapi/v1/klines" : "/api/v3/klines"
    components.queryItems = [
      .init(name: "symbol", value: ticker), .init(name: "interval", value: "1d"),
      .init(name: "startTime", value: String(Int64(day.timeIntervalSince1970 * 1000))),
      .init(name: "limit", value: String(limit)),
    ]
  }
  let configuration = URLSessionConfiguration.ephemeral
  configuration.httpCookieStorage = nil
  let session = URLSession(
    configuration: configuration, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  var request = URLRequest(url: components.url!)
  request.timeoutInterval = 35
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
    throw MarketDataError.invalid(
      "Der Kursanbieter hat die Anfrage abgelehnt. Bitte Symbol und Verfügbarkeit prüfen.")
  }
  var result = isFund ? try parseMFAPIQuotes(data) : try parseBinanceQuotes(data, futures: futures)
  if !isFund, result.prices.count == limit {
    result.warnings.append(
      "Binance liefert höchstens \(limit) Tageskurse pro Abruf. Für eine noch unvollständige Historie bitte erneut aktualisieren."
    )
  }
  return result
}
