// SPDX-License-Identifier: EPL-1.0
import CoreFoundation
import Foundation
import PortfolioCore

private func leewayNumber(_ raw: Any?) throws -> NSNumber? {
  guard let raw, !(raw is NSNull) else { return nil }
  guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
    throw MarketDataError.invalid("Leeway liefert einen ungültigen Zahlenwert.")
  }
  return number
}

public func parseLeewayQuotes(_ data: Data) throws -> QuoteResult {
  let parsed = try JSONSerialization.jsonObject(with: data)
  if let object = parsed as? [String: Any],
    let message = object["msg"] as? String, message.hasPrefix("No quotes found for ")
  {
    return QuoteResult(prices: [], source: "Leeway")
  }
  guard let rows = parsed as? [[String: Any]] else {
    throw MarketDataError.invalid("Leeway hat keine gültige Kursreihe geliefert.")
  }
  var quotes: [String: LatestQuote] = [:]
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  for row in rows {
    guard let day = row["date"] as? String, let date = format.date(from: day),
      format.string(from: date) == day
    else { throw MarketDataError.invalid("Leeway liefert ein ungültiges Kursdatum.") }
    let high = try floatingQuoteValue(leewayNumber(row["high"]))
    let low = try floatingQuoteValue(leewayNumber(row["low"]))
    let close = try floatingQuoteValue(leewayNumber(row["close"]))
    let volume = try siftingVolume(leewayNumber(row["volume"]))
    guard let close, Decimal(string: close)! > 0 else { continue }
    quotes[day] = LatestQuote(
      price: Price(date: day, value: close),
      details: .init(high: high, low: low, volume: volume), source: "Leeway")
  }
  let sorted = quotes.values.sorted { $0.price.date < $1.price.date }
  return QuoteResult(prices: sorted.map(\.price), source: "Leeway", latestQuote: sorted.last)
}

public struct LeewayTransportResponse: Sendable {
  public var data: Data
  public var statusCode: Int
  public init(data: Data, statusCode: Int) {
    self.data = data
    self.statusCode = statusCode
  }
}
public typealias LeewayTransport = @Sendable (URLRequest) async throws -> LeewayTransportResponse

private func leewayResponse(_ request: URLRequest) async throws -> LeewayTransportResponse {
  let config = URLSessionConfiguration.ephemeral
  config.httpCookieStorage = nil
  let session = URLSession(
    configuration: config, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse else {
    throw MarketDataError.invalid("Leeway hat keine HTTP-Antwort geliefert.")
  }
  return LeewayTransportResponse(data: data, statusCode: response.statusCode)
}

public func downloadLeewayQuotes(
  for security: Security, from: String, apiKey: String?, transport: LeewayTransport? = nil,
  cache: QuoteResponseCache? = nil
) async throws -> QuoteResult {
  guard let key = apiKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
    throw MarketDataError.invalid("Bitte unter Einstellungen den Leeway-API-Schlüssel hinterlegen.")
  }
  guard let ticker = security.ticker?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
    !ticker.isEmpty, ticker.range(of: "^[A-Z0-9.^:_-]+$", options: .regularExpression) != nil
  else { throw MarketDataError.invalid("Für Leeway fehlt ein gültiges Tickersymbol.") }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  guard let day = format.date(from: from), format.string(from: day) == from else {
    throw MarketDataError.invalid("Ungültiger Beginn der Leeway-Kurshistorie.")
  }
  let responseCache = cache ?? (transport == nil ? .shared : nil)
  let cacheKey = QuoteResponseCache.key(for: security, credential: key)
  try Task.checkCancellation()
  if let cached = await responseCache?.lookup(key: cacheKey, from: from) { return cached }
  var url = URLComponents(string: "https://api.leeway.tech")!
  url.path = "/api/v1/public/historicalquotes/\(ticker)"
  url.queryItems = [.init(name: "apitoken", value: key), .init(name: "from", value: from)]
  var request = URLRequest(url: url.url!)
  request.timeoutInterval = 35
  let send: LeewayTransport = transport ?? leewayResponse
  let response: LeewayTransportResponse
  do { response = try await send(request) } catch is CancellationError {
    throw CancellationError()
  } catch {
    if Task.isCancelled { throw CancellationError() }
    // Neither the response body nor the credential-bearing URL can reach user-visible errors.
    throw MarketDataError.invalid("Die Leeway-Kursdaten konnten nicht abgerufen werden.")
  }
  guard response.statusCode == 200 else {
    switch response.statusCode {
    case 401, 403:
      throw MarketDataError.invalid(
        "Leeway hat den API-Zugang abgewiesen. Bitte Schlüssel und Tarif prüfen.")
    case 429:
      throw MarketDataError.invalid("Leeway begrenzt die Abrufe. Bitte später erneut versuchen.")
    default:
      throw MarketDataError.invalid(
        "Leeway hat die Kursanfrage abgewiesen (HTTP \(response.statusCode)).")
    }
  }
  let result: QuoteResult
  do { result = try parseLeewayQuotes(response.data) } catch {
    throw MarketDataError.invalid("Leeway hat keine gültigen Kursdaten geliefert.")
  }
  try Task.checkCancellation()
  await responseCache?.store(result, key: cacheKey, from: from)
  return result
}
