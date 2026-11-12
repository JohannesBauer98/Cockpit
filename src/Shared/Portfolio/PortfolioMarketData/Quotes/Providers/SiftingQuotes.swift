// SPDX-License-Identifier: EPL-1.0
import CoreFoundation
import Foundation
import PortfolioCore

public struct SiftingQuotePage: Sendable {
  public var result: QuoteResult
  public var rowCount: Int
  public var lastDate: String?
}

private func siftingDay(_ raw: Any?) throws -> String? {
  guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
    return nil
  }
  guard let value = Decimal(string: number.stringValue), value >= -62_135_596_800_000,
    value <= 253_402_300_799_999
  else { throw MarketDataError.invalid("Sifting liefert einen ungültigen Kurszeitpunkt.") }
  return quoteDay(Double(number.int64Value) / 1000)
}

public func parseSiftingQuotes(_ data: Data) throws -> SiftingQuotePage {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let rows = root["data"] as? [Any]
  else { throw MarketDataError.invalid("Sifting hat keine gültige Kursreihe geliefert.") }
  var prices: [String: LatestQuote] = [:]
  for raw in rows {
    guard let row = raw as? [String: Any], let day = try siftingDay(row["t"]),
      let close = try floatingQuoteValue(row["c"]), Decimal(string: close)! > 0
    else { continue }
    prices[day] = LatestQuote(
      price: Price(date: day, value: close),
      details: .init(
        high: try floatingQuoteValue(row["h"]), low: try floatingQuoteValue(row["l"]),
        volume: try siftingVolume(row["v"])), source: "Sifting")
  }
  let ordered = prices.values.sorted { $0.price.date < $1.price.date }
  let lastDate = try (rows.last as? [String: Any]).flatMap { try siftingDay($0["t"]) }
  return SiftingQuotePage(
    result: QuoteResult(prices: ordered.map(\.price), source: "Sifting", latestQuote: ordered.last),
    rowCount: rows.count, lastDate: lastDate)
}

public struct SiftingTransportResponse: Sendable {
  public var data: Data
  public var statusCode: Int
  public init(data: Data, statusCode: Int) {
    self.data = data
    self.statusCode = statusCode
  }
}
public typealias SiftingTransport = @Sendable (URLRequest) async throws -> SiftingTransportResponse

private actor SiftingRequestSchedule {
  static let shared = SiftingRequestSchedule()
  private var next = Date.distantPast
  func reserve() async throws {
    let slot = max(Date(), next)
    next = slot.addingTimeInterval(0.25)
    if slot > Date() { try await Task.sleep(for: .seconds(slot.timeIntervalSinceNow)) }
    try Task.checkCancellation()
  }
}

private func siftingResponse(_ request: URLRequest) async throws -> SiftingTransportResponse {
  let config = URLSessionConfiguration.ephemeral
  config.httpCookieStorage = nil
  let session = URLSession(
    configuration: config, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse else {
    throw MarketDataError.invalid("Sifting hat keine HTTP-Antwort geliefert.")
  }
  return SiftingTransportResponse(data: data, statusCode: response.statusCode)
}

/// Bounded 900-day windows match PP's workaround for Sifting's cursor endpoint.
/// A failed later page rejects the complete update, avoiding an apparently complete partial history.
public func downloadSiftingQuotes(
  for security: Security, from: String, apiKey: String?, transport: SiftingTransport? = nil,
  cache: QuoteResponseCache? = nil
) async throws -> QuoteResult {
  guard let key = apiKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
    throw MarketDataError.invalid(
      "Bitte unter Einstellungen den Sifting-API-Schlüssel hinterlegen.")
  }
  guard let ticker = security.ticker?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
    !ticker.isEmpty, ticker.range(of: "^[A-Z0-9._:-]+$", options: .regularExpression) != nil
  else { throw MarketDataError.invalid("Für Sifting fehlt ein gültiges Tickersymbol.") }
  let configured = security.feedProperties?["SIFTINGASSETCLASS"]?.lowercased() ?? "stocks"
  guard ["stocks", "forex", "crypto", "commodities"].contains(configured) else {
    throw MarketDataError.invalid(
      "Die Sifting-Anlageklasse ist unbekannt. Bitte in der Kursquelle auswählen.")
  }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  guard let requested = format.date(from: from), format.string(from: requested) == from else {
    throw MarketDataError.invalid("Ungültiger Beginn der Sifting-Kurshistorie.")
  }
  let today = format.date(from: quoteDay(Date().timeIntervalSince1970, timeZone: .current))!
  var start = min(today, max(requested, format.date(from: "2000-01-01")!))
  let firstDay = format.string(from: start)
  let responseCache = cache ?? (transport == nil ? .shared : nil)
  let cacheKey = QuoteResponseCache.key(for: security, credential: key)
  try Task.checkCancellation()
  if let cached = await responseCache?.lookup(key: cacheKey, from: firstDay) { return cached }
  var prices: [String: Price] = [:]
  var latest: LatestQuote?
  let send: SiftingTransport = transport ?? siftingResponse
  for _ in 0..<50 {
    try Task.checkCancellation()
    let end = min(today, start.addingTimeInterval(900 * 86400))
    var url = URLComponents(string: "https://api.sifting.io")!
    url.path = "/v1/hist/\(configured)/\(ticker)/bars"
    url.queryItems = [
      .init(name: "interval", value: "1d"), .init(name: "start", value: format.string(from: start)),
      .init(name: "end", value: format.string(from: end)), .init(name: "limit", value: "1000"),
    ]
    var request = URLRequest(url: url.url!)
    request.timeoutInterval = 35
    request.setValue(key, forHTTPHeaderField: "X-API-Key")
    request.setValue("gzip", forHTTPHeaderField: "Accept-Encoding")
    var received: SiftingTransportResponse?
    for attempt in 0..<2 {
      try await SiftingRequestSchedule.shared.reserve()
      do {
        let response = try await send(request)
        if response.statusCode == 200 {
          received = response
          break
        }
        if response.statusCode == 429 {
          throw MarketDataError.invalid(
            "Sifting begrenzt die Abrufe. Bitte später erneut versuchen.")
        }
        if response.statusCode == 401 {
          throw MarketDataError.invalid("Sifting hat den API-Schlüssel abgewiesen.")
        }
        if response.statusCode == 403 {
          throw MarketDataError.invalid(
            "Der Sifting-Zugang erlaubt diesen Abruf nicht. Bitte Tarif, Anlageklasse und Symbol prüfen."
          )
        }
        if ![502, 503, 504].contains(response.statusCode) || attempt == 1 {
          throw MarketDataError.invalid(
            "Sifting hat die Kursanfrage abgewiesen (HTTP \(response.statusCode)).")
        }
      } catch is CancellationError { throw CancellationError() } catch let error as MarketDataError
      { throw error } catch {
        if Task.isCancelled { throw CancellationError() }
        if attempt == 1 {
          throw MarketDataError.invalid("Die Sifting-Kursdaten konnten nicht abgerufen werden.")
        }
      }
      try await Task.sleep(for: .seconds(2))
    }
    guard let received else {
      throw MarketDataError.invalid("Sifting hat keine Kursdaten geliefert.")
    }
    let page = try parseSiftingQuotes(received.data)
    for price in page.result.prices { prices[price.date] = price }
    if let candidate = page.result.latestQuote,
      latest == nil || candidate.price.date >= latest!.price.date
    {
      latest = candidate
    }
    if page.rowCount >= 1000 {
      guard let last = page.lastDate.flatMap({ format.date(from: $0) }), last > start else {
        throw MarketDataError.invalid(
          "Sifting wiederholt eine volle Ergebnisseite ohne Datumsfortschritt.")
      }
      start = last.addingTimeInterval(86400)
      if start <= today { continue }
    } else if end < today {
      start = end.addingTimeInterval(86400)
      continue
    }
    let result = QuoteResult(
      prices: prices.values.sorted { $0.date < $1.date }, source: "Sifting", latestQuote: latest)
    try Task.checkCancellation()
    await responseCache?.store(result, key: cacheKey, from: firstDay)
    return result
  }
  throw MarketDataError.invalid(
    "Sifting-Historie überschreitet 50 Abfragefenster und wurde nicht übernommen.")
}
