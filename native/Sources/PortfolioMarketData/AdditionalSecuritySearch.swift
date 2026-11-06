// SPDX-License-Identifier: EPL-1.0
// Field rules follow PP 0.90.0 search providers; original JAR fixtures verify result creation.
import CoreFoundation
import CryptoKit
import Foundation
import PortfolioCore

private func additionalSearchJSON(_ data: Data) throws -> Any {
  guard data.count <= 20 * 1024 * 1024 else {
    throw MarketDataError.invalid("Die Suchantwort ist zu groß.")
  }
  do { return try JSONSerialization.jsonObject(with: data) } catch {
    throw MarketDataError.invalid("Der Suchanbieter liefert kein lesbares JSON.")
  }
}

private func searchValue(_ value: Any?) -> String? {
  guard let value, !(value is NSNull) else { return nil }
  if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
    return number.stringValue
  }
  return searchText(value)
}

private func optionalSearchValue(_ value: Any?) -> String? {
  guard let text = searchText(value), !["null", "N/A"].contains(text) else { return nil }
  return text
}

private func searchInitialQuote(_ row: [String: Any]) -> (Price, LatestQuoteDetails)? {
  guard let text = searchValue(row["previousClose"]), let number = Double(text),
    let day = row["previousCloseDate"] as? String, day.count == 10
  else { return nil }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  guard let date = format.date(from: day), format.string(from: date) == day else { return nil }
  // Original EOD Result.from casts Double * 1e8 to long (truncation, not Math.round).
  let scaled = number * 100_000_000
  guard scaled.isFinite, scaled > 0, scaled < Double(Int64.max) else { return nil }
  let value = NSDecimalNumber(decimal: Decimal(Int64(scaled)) / 100_000_000).stringValue
  return (Price(date: day, value: value), LatestQuoteDetails(volume: "0"))
}

public func parseAdditionalSecuritySearch(_ data: Data, provider: String, query: String = "") throws
  -> [SecuritySearchResult]
{
  let json = try additionalSearchJSON(data)
  let rows: [Any]
  switch provider {
  case "TWELVEDATA":
    guard let object = json as? [String: Any], let data = object["data"] as? [Any] else {
      throw MarketDataError.invalid("Twelve Data liefert keine gültigen Suchergebnisse.")
    }
    rows = data
  case "FINNHUB-CANDLE":
    guard let object = json as? [String: Any], let result = object["result"] as? [Any] else {
      throw MarketDataError.invalid("Finnhub liefert keine gültigen Suchergebnisse.")
    }
    rows = result
  case "DIVVYDIARY":
    guard let object = json as? [String: Any], optionalSearchValue(object["symbol"]) != nil else {
      throw MarketDataError.invalid("DivvyDiary liefert kein Wertpapier mit gültigem Symbol.")
    }
    rows = [object]
  case "LEEWAY", "EODHISTORICALDATA", "COINGECKO":
    guard let data = json as? [Any] else {
      throw MarketDataError.invalid("Der Suchanbieter liefert keine gültige Trefferliste.")
    }
    rows = data
  default: throw MarketDataError.invalid("Unbekannter Suchanbieter.")
  }
  guard rows.count <= 100_000 else {
    throw MarketDataError.invalid("Die Trefferliste ist zu groß.")
  }
  var results: [SecuritySearchResult] = []
  for (index, raw) in rows.enumerated() {
    if index % 1024 == 0 { try Task.checkCancellation() }
    guard let row = raw as? [String: Any] else { continue }
    switch provider {
    case "TWELVEDATA", "LEEWAY", "EODHISTORICALDATA":
      let twelve = provider == "TWELVEDATA"
      guard let code = searchValue(row[twelve ? "symbol" : "Code"]), !code.isEmpty else { continue }
      let exchange = searchText(row[twelve ? "mic_code" : "Exchange"])
      let symbol = code + (exchange.map { "." + $0 } ?? "")
      let name = searchText(row[twelve ? "instrument_name" : "Name"]) ?? symbol
      let type = searchText(row[twelve ? "instrument_type" : "Type"])
      let currency = searchCurrency(
        row[twelve ? "currency" : provider == "LEEWAY" ? "currencyCode" : "Currency"])
      let initial = provider == "EODHISTORICALDATA" ? searchInitialQuote(row) : nil
      results.append(
        SecuritySearchResult(
          provider: provider, symbol: symbol, name: name, currency: currency,
          isin: twelve ? nil : optionalSearchValue(row["ISIN"]), exchange: exchange,
          securityType: provider == "EODHISTORICALDATA" ? type : searchType(type),
          latest: initial?.0, latestDetails: initial?.1))
    case "FINNHUB-CANDLE":
      guard let symbol = searchValue(row["symbol"]), !symbol.isEmpty else { continue }
      results.append(
        SecuritySearchResult(
          provider: provider, symbol: symbol,
          name: searchValue(row["description"]) ?? symbol, securityType: searchValue(row["type"])))
    case "COINGECKO":
      guard let id = searchText(row["id"]), let symbol = searchText(row["symbol"]) else { continue }
      let name = searchText(row["name"])
      // Original filtering is case-sensitive and checks name or coin ID, not the ticker.
      guard query.isEmpty || id.contains(query) || name?.contains(query) == true else { continue }
      results.append(
        SecuritySearchResult(
          provider: provider, symbol: symbol.uppercased(), name: name ?? id,
          exchange: id, securityType: "Kryptowährung", feedProperties: ["COINGECKOCOINID": id],
          latestFeed: "MANUAL"))
    case "DIVVYDIARY":
      guard var symbol = optionalSearchValue(row["symbol"]) else { continue }
      let exchange = optionalSearchValue(row["exchange"])
      if !symbol.contains("."), let exchange, let suffix = divvyDiaryExchangeSuffixes[exchange] {
        symbol += "." + suffix
      }
      results.append(
        SecuritySearchResult(
          provider: "MANUAL", symbol: symbol, name: optionalSearchValue(row["name"]) ?? symbol,
          currency: searchCurrency(row["currency"]), isin: optionalSearchValue(row["isin"]),
          wkn: optionalSearchValue(row["wkn"]), exchange: exchange))
    default: break
    }
  }
  return uniqueSearchResults(results)
}

/// PP's Luhn-style ISIN check, including internal institutional prefix exemptions.
public func isValidSearchISIN(_ text: String) -> Bool {
  guard text.count == 12 else {
    return false
  }
  if Set(["DU", "EV", "HF", "HS", "QS", "QT", "QU", "QY", "TE", "XF", "XX", "ZZ"]).contains(
    String(text.prefix(2)))
  {
    return true
  }
  let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ")
  var sum = 0
  var even = false
  for character in text.reversed() {
    guard let value = characters.firstIndex(of: character) else { return false }
    let digit = value % 10 * (even ? 2 : 1)
    sum += digit > 9 ? digit - 9 : digit
    even.toggle()
    if value >= 10 {
      sum += value / 10 * (even ? 2 : 1)
      even.toggle()
    }
  }
  return sum % 10 == 0
}

public struct SearchTransportResponse: Sendable {
  public var data: Data
  public var statusCode: Int
  public init(data: Data, statusCode: Int) {
    self.data = data
    self.statusCode = statusCode
  }
}
public typealias SearchTransport = @Sendable (URLRequest) async throws -> SearchTransportResponse

public actor SecuritySearchCache {
  public static let shared = SecuritySearchCache()
  private struct Entry {
    var data: Data
    var expires: Date
    var access: UInt64
  }
  private var entries: [String: Entry] = [:]
  private var access: UInt64 = 0
  private let lifetime: TimeInterval
  private let capacity: Int
  public init(lifetime: TimeInterval = 300, capacity: Int = 12) {
    self.lifetime = max(0, lifetime)
    self.capacity = max(1, capacity)
  }
  public nonisolated static func key(provider: String, query: String, credential: String?) -> String
  {
    let data = try! JSONSerialization.data(withJSONObject: [
      provider, provider == "COINGECKO" ? "" : query, credential ?? "",
    ])
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  public func lookup(key: String, now: Date = Date()) -> Data? {
    guard var entry = entries[key] else { return nil }
    guard entry.expires > now else {
      entries[key] = nil
      return nil
    }
    access &+= 1
    entry.access = access
    entries[key] = entry
    return entry.data
  }
  public func store(_ data: Data, key: String, now: Date = Date()) {
    guard lifetime > 0, data.count <= 20 * 1024 * 1024 else { return }
    entries = entries.filter { $0.value.expires > now }
    if entries[key] == nil, entries.count >= capacity,
      let oldest = entries.min(by: { $0.value.access < $1.value.access })?.key
    {
      entries[oldest] = nil
    }
    access &+= 1
    entries[key] = Entry(data: data, expires: now.addingTimeInterval(lifetime), access: access)
  }
}

private func additionalSearchResponse(_ request: URLRequest) async throws -> SearchTransportResponse
{
  let config = URLSessionConfiguration.ephemeral
  config.httpCookieStorage = nil
  config.httpShouldSetCookies = false
  config.urlCredentialStorage = nil
  let session = URLSession(
    configuration: config, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse else {
    throw MarketDataError.invalid("Der Suchanbieter hat keine HTTP-Antwort geliefert.")
  }
  return SearchTransportResponse(data: data, statusCode: response.statusCode)
}

public func searchAdditionalSecurities(
  query: String, provider: String, apiKey: String?, transport: SearchTransport? = nil,
  cache: SecuritySearchCache? = nil
) async throws -> [SecuritySearchResult] {
  let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !query.isEmpty, query.utf8.count <= 256,
    query.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
  else {
    throw MarketDataError.invalid(
      "Bitte einen Suchtext mit höchstens 256 UTF-8-Bytes ohne Steuerzeichen eingeben.")
  }
  let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
  if let key,
    key.count > 4096
      || !key.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
  {
    throw MarketDataError.invalid("Der API-Schlüssel enthält ungültige Zeichen.")
  }
  guard provider == "COINGECKO" || key?.isEmpty == false else {
    throw MarketDataError.invalid(
      "Bitte zuerst den API-Schlüssel für diesen Suchanbieter in den Einstellungen hinterlegen.")
  }
  var url: URLComponents
  var header: (String, String)?
  switch provider {
  case "TWELVEDATA":
    url = URLComponents(string: "https://api.twelvedata.com/symbol_search")!
    url.queryItems = [.init(name: "symbol", value: query), .init(name: "apikey", value: key)]
  case "FINNHUB-CANDLE":
    url = URLComponents(string: "https://api.finnhub.io/api/v1/search")!
    url.queryItems = [.init(name: "q", value: query)]
    header = ("X-Finnhub-Token", key!)
  case "EODHISTORICALDATA":
    url = URLComponents(string: "https://eodhd.com")!
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    url.percentEncodedPath =
      "/api/search/" + query.addingPercentEncoding(withAllowedCharacters: allowed)!
    url.queryItems = [.init(name: "api_token", value: key), .init(name: "fmt", value: "json")]
  case "LEEWAY":
    guard isValidSearchISIN(query) else {
      throw MarketDataError.invalid("Leeway benötigt eine ISIN mit gültiger Prüfziffer.")
    }
    url = URLComponents(string: "https://api.leeway.tech")!
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    url.percentEncodedPath =
      "/api/v1/public/general/isin/" + query.addingPercentEncoding(withAllowedCharacters: allowed)!
    url.queryItems = [.init(name: "apitoken", value: key)]
  case "DIVVYDIARY":
    guard query.range(of: "^[A-Z]{2}[A-Z0-9]{9}[0-9]$", options: .regularExpression) != nil else {
      throw MarketDataError.invalid("DivvyDiary sucht nach einer ISIN mit zwölf Zeichen.")
    }
    url = URLComponents(string: "https://api.divvydiary.com/symbols/\(query)")!
    header = ("X-API-Key", key!)
  case "COINGECKO":
    url = URLComponents(string: "https://api.coingecko.com/api/v3/coins/list")!
    if let key, !key.isEmpty { header = ("x-cg-demo-api-key", key) }
  default: throw MarketDataError.invalid("Unbekannter Suchanbieter.")
  }
  try Task.checkCancellation()
  let responseCache = cache ?? (transport == nil ? .shared : nil)
  let cacheKey = SecuritySearchCache.key(provider: provider, query: query, credential: key)
  if let data = await responseCache?.lookup(key: cacheKey) {
    let result = try parseAdditionalSecuritySearch(data, provider: provider, query: query)
    try Task.checkCancellation()
    return result
  }
  var request = URLRequest(url: url.url!)
  request.timeoutInterval = 30
  request.setValue("application/json", forHTTPHeaderField: "Accept")
  request.setValue("Vermoegen/1.0", forHTTPHeaderField: "User-Agent")
  if let header { request.setValue(header.1, forHTTPHeaderField: header.0) }
  let send = transport ?? additionalSearchResponse
  let response: SearchTransportResponse
  do { response = try await send(request) } catch is CancellationError {
    throw CancellationError()
  } catch {
    if Task.isCancelled { throw CancellationError() }
    throw MarketDataError.invalid("Der Suchanbieter konnte nicht erreicht werden.")
  }
  try Task.checkCancellation()
  guard response.statusCode == 200 else {
    if response.statusCode == 401 || response.statusCode == 403 {
      throw MarketDataError.invalid(
        "Der Suchanbieter hat den Zugang abgewiesen. Bitte API-Schlüssel und Tarif prüfen.")
    }
    if response.statusCode == 429 {
      throw MarketDataError.invalid(
        "Der Suchanbieter begrenzt die Anfragen. Bitte später erneut versuchen.")
    }
    throw MarketDataError.invalid(
      "Der Suchanbieter hat die Anfrage abgewiesen (HTTP \(response.statusCode)).")
  }
  let result: [SecuritySearchResult]
  do {
    result = try parseAdditionalSecuritySearch(response.data, provider: provider, query: query)
  } catch is CancellationError {
    throw CancellationError()
  } catch {
    throw MarketDataError.invalid("Der Suchanbieter hat keine gültigen Ergebnisse geliefert.")
  }
  try Task.checkCancellation()
  // An empty/malformed coin catalog must be retried. A valid full catalog may match no query.
  let cacheable: Bool
  if provider == "COINGECKO" {
    cacheable = !(try parseAdditionalSecuritySearch(response.data, provider: provider, query: ""))
      .isEmpty
  } else {
    cacheable = true
  }
  if cacheable {
    await responseCache?.store(response.data, key: cacheKey)
  }
  return result
}
