// SPDX-License-Identifier: EPL-1.0
import CoreFoundation
import Foundation
import PortfolioCore

private func datasetDateFormat() -> DateFormatter {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  return format
}

private func finnhubNumber(_ raw: Any?) throws -> NSNumber? {
  guard let raw, !(raw is NSNull) else { return nil }
  guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
    throw MarketDataError.invalid("Finnhub liefert einen ungültigen Zahlenwert.")
  }
  return number
}

private func finnhubDay(_ raw: Any?) throws -> String {
  guard let number = try finnhubNumber(raw), let value = Decimal(string: number.stringValue),
    value >= -62_135_596_800, value <= 253_402_300_799,
    value == Decimal(number.int64Value)
  else { throw MarketDataError.invalid("Finnhub liefert einen ungültigen Kurszeitpunkt.") }
  return quoteDay(number.doubleValue)
}

public func parseFinnhubQuotes(_ data: Data) throws -> QuoteResult {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
    throw MarketDataError.invalid("Finnhub hat keine gültige Kursantwort geliefert.")
  }
  if root["s"] as? String == "no_data" { return QuoteResult(prices: [], source: "Finnhub") }
  guard root["s"] as? String == "ok", let times = root["t"] as? [Any],
    let high = root["h"] as? [Any], let low = root["l"] as? [Any], let close = root["c"] as? [Any],
    times.count == high.count, times.count == low.count, times.count == close.count
  else { throw MarketDataError.invalid("Finnhub liefert unvollständige Kursreihen.") }
  var quotes: [String: LatestQuote] = [:]
  for i in times.indices {
    let day = try finnhubDay(times[i])
    let value = try floatingQuoteValue(finnhubNumber(close[i]))
    let h = try floatingQuoteValue(finnhubNumber(high[i]))
    let l = try floatingQuoteValue(finnhubNumber(low[i]))
    guard let value, Decimal(string: value)! > 0 else { continue }
    // Original historical Finnhub leaves volume at LatestSecurityPrice's default zero.
    quotes[day] = LatestQuote(
      price: Price(date: day, value: value), details: .init(high: h, low: l, volume: "0"),
      source: "Finnhub")
  }
  let sorted = quotes.values.sorted { $0.price.date < $1.price.date }
  return QuoteResult(prices: sorted.map(\.price), source: "Finnhub", latestQuote: sorted.last)
}

public func parseFinnhubLatestQuote(_ data: Data) throws -> LatestQuote? {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
    throw MarketDataError.invalid("Finnhub liefert keinen gültigen aktuellen Kurs.")
  }
  let day = try finnhubDay(root["t"])
  let value = try floatingQuoteValue(finnhubNumber(root["c"]))
  let high = try floatingQuoteValue(finnhubNumber(root["h"]))
  let low = try floatingQuoteValue(finnhubNumber(root["l"]))
  guard let value, Decimal(string: value)! > 0 else { return nil }
  return LatestQuote(
    price: Price(date: day, value: value), details: .init(high: high, low: low), source: "Finnhub")
}

private func quandlPrice(_ raw: Any) throws -> String? {
  if raw is NSNull || (raw as? String).map({ ["N/A", "null", "NaN", "."].contains($0) }) == true {
    return nil
  }
  guard let decimal = quoteDecimal(raw) else {
    throw MarketDataError.invalid("Nasdaq Data Link liefert einen ungültigen Kurs.")
  }
  if decimal < 0 { return nil }
  guard let value = quoteValue(raw) else {
    throw MarketDataError.invalid(
      "Ein Nasdaq-Data-Link-Kurs liegt außerhalb des darstellbaren Bereichs.")
  }
  return value
}

private func quandlVolume(_ raw: Any) throws -> String? {
  if raw is NSNull || (raw as? String).map({ ["N/A", "null"].contains($0) }) == true { return nil }
  guard var value = quoteDecimal(raw), value >= Decimal(Int64.min), value <= Decimal(Int64.max)
  else {
    throw MarketDataError.invalid("Nasdaq Data Link liefert ein ungültiges Volumen.")
  }
  var integer = Decimal()
  NSDecimalRound(&integer, &value, 0, value >= 0 ? .down : .up)
  let result = Int32(truncatingIfNeeded: NSDecimalNumber(decimal: integer).int64Value)
  return result == -1 ? nil : String(result)
}

public func parseQuandlQuotes(_ data: Data, closeColumn: String? = nil) throws -> QuoteResult {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let dataset = root["dataset_data"] as? [String: Any],
    let columns = dataset["column_names"] as? [String]
  else { throw MarketDataError.invalid("Nasdaq Data Link liefert keinen gültigen Datensatz.") }
  var dateIndex: Int?
  var highIndex: Int?
  var lowIndex: Int?
  var closeIndex: Int?
  var volumeIndex: Int?
  for (index, name) in columns.enumerated() {
    switch name {
    case "Date", "DATE": dateIndex = index
    case "High": highIndex = index
    case "Low": lowIndex = index
    case "Close", "Net Asset Value": closeIndex = index
    case "Traded Volume": volumeIndex = index
    default: break
    }
  }
  if let closeColumn, let index = columns.firstIndex(of: closeColumn) { closeIndex = index }
  guard let dateIndex, let closeIndex else {
    throw MarketDataError.invalid("Im Nasdaq-Data-Link-Datensatz fehlen Datum oder Schlusskurs.")
  }
  if dataset["data"] == nil || dataset["data"] is NSNull {
    return QuoteResult(prices: [], source: "Nasdaq Data Link")
  }
  guard let rows = dataset["data"] as? [[Any]] else {
    throw MarketDataError.invalid("Nasdaq Data Link liefert ungültige Kurszeilen.")
  }
  let format = datasetDateFormat()
  var quotes: [String: LatestQuote] = [:]
  let greatestIndex = [dateIndex, closeIndex, highIndex, lowIndex, volumeIndex].compactMap { $0 }
    .max()!
  for row in rows {
    guard row.count > greatestIndex, let day = row[dateIndex] as? String,
      let date = format.date(from: day), format.string(from: date) == day
    else {
      throw MarketDataError.invalid(
        "Eine Nasdaq-Data-Link-Kurszeile ist unvollständig oder enthält ein ungültiges Datum.")
    }
    let high = try highIndex.flatMap { try quandlPrice(row[$0]) }
    let low = try lowIndex.flatMap { try quandlPrice(row[$0]) }
    let close = try quandlPrice(row[closeIndex])
    let volume = try volumeIndex.flatMap { try quandlVolume(row[$0]) }
    guard let close, Decimal(string: close)! > 0 else { continue }
    quotes[day] = LatestQuote(
      price: Price(date: day, value: close), details: .init(high: high, low: low, volume: volume),
      source: "Nasdaq Data Link")
  }
  let sorted = quotes.values.sorted { $0.price.date < $1.price.date }
  return QuoteResult(
    prices: sorted.map(\.price), source: "Nasdaq Data Link", latestQuote: sorted.last)
}

public struct DatasetQuoteResponse: Sendable {
  public var data: Data
  public var statusCode: Int
  public init(data: Data, statusCode: Int) {
    self.data = data
    self.statusCode = statusCode
  }
}
public typealias DatasetQuoteTransport = @Sendable (URLRequest) async throws -> DatasetQuoteResponse

private func datasetResponse(_ request: URLRequest) async throws -> DatasetQuoteResponse {
  let config = URLSessionConfiguration.ephemeral
  config.httpCookieStorage = nil
  let session = URLSession(
    configuration: config, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse else {
    throw MarketDataError.invalid("Der Anbieter hat keine HTTP-Antwort geliefert.")
  }
  return DatasetQuoteResponse(data: data, statusCode: response.statusCode)
}

private func requestDatasetQuote(
  for security: Security, from: String?, latest: Bool, apiKey: String?,
  transport: DatasetQuoteTransport?
) async throws -> Data {
  let finnhub = security.feed == "FINNHUB-CANDLE"
  guard finnhub || security.feed == "QUANDL-DATASETS" else {
    throw MarketDataError.invalid("Unbekannte Datensatz-Kursquelle.")
  }
  let name = finnhub ? "Finnhub" : "Nasdaq Data Link"
  guard let key = apiKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
    throw MarketDataError.invalid(
      "Bitte unter Einstellungen den \(name)-API-Schlüssel hinterlegen.")
  }
  let format = datasetDateFormat()
  let start: Date?
  if let from {
    guard let date = format.date(from: from), format.string(from: date) == from else {
      throw MarketDataError.invalid("Ungültiger Beginn der Kurshistorie.")
    }
    start = date
  } else {
    start = nil
  }
  var url: URLComponents
  if finnhub {
    guard let ticker = security.ticker?.trimmingCharacters(in: .whitespacesAndNewlines),
      !ticker.isEmpty,
      ticker.range(of: "^[A-Za-z0-9.^:_-]+$", options: .regularExpression) != nil
    else { throw MarketDataError.invalid("Für Finnhub fehlt ein gültiges Tickersymbol.") }
    url = URLComponents(string: "https://api.finnhub.io")!
    url.path = latest ? "/api/v1/quote" : "/api/v1/stock/candle"
    url.queryItems = [.init(name: "token", value: key), .init(name: "symbol", value: ticker)]
    if !latest {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(secondsFromGMT: 0)!
      let localDay = format.date(from: quoteDay(Date().timeIntervalSince1970, timeZone: .current))!
      let earliest = start ?? calendar.date(byAdding: .year, value: -10, to: localDay)!
      url.queryItems! += [
        .init(name: "resolution", value: "D"),
        .init(name: "from", value: String(Int64(earliest.timeIntervalSince1970))),
        .init(name: "to", value: String(Int64(Date().timeIntervalSince1970))),
      ]
    }
  } else {
    guard let code = security.feedProperties?["QUANDLCODE"],
      code.range(of: "^[A-Za-z0-9_-]+/[A-Za-z0-9_-]+$", options: .regularExpression) != nil
    else {
      throw MarketDataError.invalid(
        "Für Nasdaq Data Link fehlt der Datensatzcode DATABASE/DATASET.")
    }
    url = URLComponents(string: "https://data.nasdaq.com")!
    url.path = "/api/v3/datasets/\(code)/data.json"
    url.queryItems = [.init(name: "api_key", value: key)]
    if latest {
      url.queryItems?.append(.init(name: "limit", value: "1"))
    } else if let from {
      url.queryItems?.append(.init(name: "start_date", value: from))
    }
  }
  var request = URLRequest(url: url.url!)
  request.timeoutInterval = 35
  let send: DatasetQuoteTransport = transport ?? datasetResponse
  try Task.checkCancellation()
  let response: DatasetQuoteResponse
  do { response = try await send(request) } catch is CancellationError {
    throw CancellationError()
  } catch {
    if Task.isCancelled { throw CancellationError() }
    throw MarketDataError.invalid("Die \(name)-Kursdaten konnten nicht abgerufen werden.")
  }
  try Task.checkCancellation()
  guard response.statusCode == 200 else {
    if response.statusCode == 403 {
      throw MarketDataError.invalid(
        "\(name) erlaubt diesen Abruf nicht. Bitte Schlüssel und Freigabe im gebuchten Tarif prüfen."
      )
    }
    if response.statusCode == 429 {
      throw MarketDataError.invalid("\(name) begrenzt die Abrufe. Bitte später erneut versuchen.")
    }
    throw MarketDataError.invalid(
      "\(name) hat die Anfrage abgewiesen (HTTP \(response.statusCode)).")
  }
  return response.data
}

public func downloadDatasetQuotes(
  for security: Security, from: String?, apiKey: String?, transport: DatasetQuoteTransport? = nil
) async throws -> QuoteResult {
  let data = try await requestDatasetQuote(
    for: security, from: from, latest: false, apiKey: apiKey, transport: transport)
  do {
    return try security.feed == "FINNHUB-CANDLE"
      ? parseFinnhubQuotes(data)
      : parseQuandlQuotes(data, closeColumn: security.feedProperties?["QUANDLCLOSE"])
  } catch {
    throw MarketDataError.invalid(
      "Der Kursanbieter hat keine vollständigen gültigen Kursdaten geliefert.")
  }
}

public func downloadDatasetLatestQuote(
  for security: Security, apiKey: String?, transport: DatasetQuoteTransport? = nil
) async throws -> LatestQuote? {
  let data = try await requestDatasetQuote(
    for: security, from: nil, latest: true, apiKey: apiKey, transport: transport)
  do {
    return try security.feed == "FINNHUB-CANDLE"
      ? parseFinnhubLatestQuote(data)
      : parseQuandlQuotes(data, closeColumn: security.feedProperties?["QUANDLCLOSE"]).latestQuote
  } catch {
    throw MarketDataError.invalid("Der Kursanbieter hat keinen gültigen aktuellen Kurs geliefert.")
  }
}
