// SPDX-License-Identifier: EPL-1.0
import CoreFoundation
import CryptoKit
import Foundation
import PortfolioCore

private func dividendDay(_ raw: Any?) throws -> String? {
  guard let raw, !(raw is NSNull) else { return nil }
  guard let text = raw as? String else {
    throw MarketDataError.invalid("DivvyDiary liefert ein ungültiges Datum.")
  }
  if ["null", "\"N/A\""].contains(text) { return nil }
  let day = String(text.prefix(10))
  guard day.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil else {
    throw MarketDataError.invalid("DivvyDiary liefert ein ungültiges Datum.")
  }
  let parts = day.split(separator: "-").map { Int($0)! }
  let (year, month, date) = (parts[0], parts[1], parts[2])
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  guard year > 0, (1...12).contains(month), (1...days[month - 1]).contains(date) else {
    throw MarketDataError.invalid("DivvyDiary liefert ein ungültiges Kalenderdatum.")
  }
  return day
}

/// PP's dividend feed rounds per-share Money with Math.round(Double * 100), not quote precision.
public func parseDivvyDiaryDividends(_ data: Data) throws -> [SecurityEvent] {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let rows = root["dividends"] as? [[String: Any]], rows.count <= 100_000
  else { throw MarketDataError.invalid("DivvyDiary liefert keine gültigen Dividendenereignisse.") }
  return try rows.map { row in
    let exDate = try dividendDay(row["exDate"])
    let paymentDate = try dividendDay(row["payDate"])
    guard let number = row["amount"] as? NSNumber,
      CFGetTypeID(number) != CFBooleanGetTypeID(),
      let currency = row["currency"] as? String,
      currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil
    else {
      throw MarketDataError.invalid("DivvyDiary liefert einen ungültigen Betrag oder eine Währung.")
    }
    let scaled = number.doubleValue * 100
    guard scaled.isFinite, abs(scaled) <= 9_007_199_254_740_991 else {
      throw MarketDataError.invalid(
        "Ein Dividendenbetrag liegt außerhalb des darstellbaren Bereichs.")
    }
    let lower = floor(scaled)
    let cents = Int64(scaled - lower >= 0.5 ? lower + 1 : lower)
    let amount = NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue
    return SecurityEvent(
      date: exDate ?? "", type: "DIVIDEND_PAYMENT", source: "divvydiary.com",
      paymentDate: paymentDate, amount: amount, currency: currency)
  }
}

/// In-memory successful-response cache; the key contains only a digest of ISIN and credential.
public actor DividendResponseCache {
  public static let shared = DividendResponseCache()
  private struct Entry {
    var events: [SecurityEvent]
    var expires: Date
    var access: UInt64
  }
  private var entries: [String: Entry] = [:]
  private var access: UInt64 = 0
  private let lifetime: TimeInterval
  private let capacity: Int
  public init(lifetime: TimeInterval = 300, capacity: Int = 50) {
    self.lifetime = max(0, lifetime)
    self.capacity = max(1, capacity)
  }
  public nonisolated static func key(isin: String, credential: String) -> String {
    let data = try! JSONSerialization.data(withJSONObject: [isin, credential])
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  public func lookup(key: String, now: Date = Date()) -> [SecurityEvent]? {
    guard var entry = entries[key] else { return nil }
    guard entry.expires > now else {
      entries[key] = nil
      return nil
    }
    access &+= 1
    entry.access = access
    entries[key] = entry
    return entry.events
  }
  public func store(_ events: [SecurityEvent], key: String, now: Date = Date()) {
    guard lifetime > 0 else { return }
    entries = entries.filter { $0.value.expires > now }
    if entries[key] == nil, entries.count >= capacity,
      let oldest = entries.min(by: { $0.value.access < $1.value.access })?.key
    {
      entries[oldest] = nil
    }
    access &+= 1
    entries[key] = Entry(events: events, expires: now.addingTimeInterval(lifetime), access: access)
  }
}

public struct DividendTransportResponse: Sendable {
  public var data: Data
  public var statusCode: Int
  public init(data: Data, statusCode: Int) {
    self.data = data
    self.statusCode = statusCode
  }
}
public typealias DividendTransport =
  @Sendable (URLRequest) async throws -> DividendTransportResponse

public func canRequestDividendEvents(for security: Security) -> Bool {
  guard let isin = security.isin?.trimmingCharacters(in: .whitespacesAndNewlines) else {
    return false
  }
  return isin.range(of: "^[A-Z]{2}[A-Z0-9]{9}[0-9]$", options: .regularExpression) != nil
}

private func dividendResponse(_ request: URLRequest) async throws -> DividendTransportResponse {
  let config = URLSessionConfiguration.ephemeral
  config.httpCookieStorage = nil
  let session = URLSession(
    configuration: config, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse else {
    throw MarketDataError.invalid("DivvyDiary hat keine HTTP-Antwort geliefert.")
  }
  return DividendTransportResponse(data: data, statusCode: response.statusCode)
}

public func downloadDivvyDiaryDividends(
  for security: Security, apiKey: String?, transport: DividendTransport? = nil,
  cache: DividendResponseCache? = nil
) async throws -> [SecurityEvent] {
  guard let isin = security.isin?.trimmingCharacters(in: .whitespacesAndNewlines), !isin.isEmpty
  else { return [] }
  guard isin.range(of: "^[A-Z]{2}[A-Z0-9]{9}[0-9]$", options: .regularExpression) != nil else {
    throw MarketDataError.invalid("Für DivvyDiary wird eine gültige ISIN benötigt.")
  }
  guard let key = apiKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
    key.count <= 4096,
    key.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
  else {
    throw MarketDataError.invalid(
      "Bitte unter Einstellungen den DivvyDiary-API-Schlüssel hinterlegen.")
  }
  let responseCache = cache ?? (transport == nil ? .shared : nil)
  let cacheKey = DividendResponseCache.key(isin: isin, credential: key)
  try Task.checkCancellation()
  if let cached = await responseCache?.lookup(key: cacheKey) { return cached }
  var url = URLComponents(string: "https://api.divvydiary.com")!
  url.path = "/symbols/\(isin)"
  var request = URLRequest(url: url.url!)
  request.timeoutInterval = 35
  request.setValue(key, forHTTPHeaderField: "X-API-Key")
  request.setValue("Vermoegen/1.0", forHTTPHeaderField: "User-Agent")
  let send = transport ?? dividendResponse
  let response: DividendTransportResponse
  do { response = try await send(request) } catch is CancellationError {
    throw CancellationError()
  } catch {
    if Task.isCancelled { throw CancellationError() }
    throw MarketDataError.invalid("Die Dividendenereignisse konnten nicht abgerufen werden.")
  }
  try Task.checkCancellation()
  guard response.statusCode == 200 else {
    switch response.statusCode {
    case 401, 403:
      throw MarketDataError.invalid(
        "DivvyDiary hat den API-Zugang abgewiesen. Bitte Schlüssel und Tarif prüfen.")
    case 429:
      throw MarketDataError.invalid(
        "DivvyDiary begrenzt die Abrufe. Bitte später erneut versuchen.")
    default:
      throw MarketDataError.invalid(
        "DivvyDiary hat die Anfrage abgewiesen (HTTP \(response.statusCode)).")
    }
  }
  let events: [SecurityEvent]
  do { events = try parseDivvyDiaryDividends(response.data) } catch {
    // Provider payloads and transport errors may contain credentials; never expose them.
    throw MarketDataError.invalid("DivvyDiary hat keine gültigen Dividendenereignisse geliefert.")
  }
  try Task.checkCancellation()
  await responseCache?.store(events, key: cacheKey)
  return events
}

/// Preserve unrelated concurrent notes/quotes while rejecting changed source or dividend state.
@discardableResult public func mergeDownloadedDividendEvents(
  _ incoming: [SecurityEvent], snapshot: Security, into security: inout Security
) throws -> DividendEventMerge {
  guard snapshot.id == security.id, snapshot.isin == security.isin,
    (snapshot.events ?? []).filter({ $0.type == "DIVIDEND_PAYMENT" })
      == (security.events ?? []).filter({ $0.type == "DIVIDEND_PAYMENT" })
  else {
    throw MarketDataError.invalid(
      "Das Wertpapier oder seine Dividendenereignisse wurde inzwischen geändert. Bitte erneut abrufen."
    )
  }
  let result = try mergeDividendEvents(security, incoming: incoming)
  security = result.security
  return result
}
