import Foundation
import PortfolioCore

public func parseAlphaVantageQuotes(_ data: Data) throws -> QuoteResult {
  guard let text = String(data: data, encoding: .utf8) else {
    throw MarketDataError.invalid("Alpha Vantage liefert keine lesbare Kursdatei.")
  }
  var lines = text.components(separatedBy: .newlines).filter {
    !$0.trimmingCharacters(in: .whitespaces).isEmpty
  }
  guard !lines.isEmpty,
    lines.removeFirst().trimmingCharacters(in: .whitespacesAndNewlines)
      == "timestamp,open,high,low,close,volume"
  else {
    throw MarketDataError.invalid(
      "Alpha Vantage hat keine Kursreihe geliefert. Bitte API-Schlüssel, Kontingent und Freigabe für die angefragte Historie prüfen."
    )
  }
  let records = try lines.map { line -> [String: String] in
    let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    guard fields.count == 6 else {
      throw MarketDataError.invalid("Eine Alpha-Vantage-Kurszeile ist unvollständig.")
    }
    return ["date": String(fields[0].prefix(10)), "close": fields[4]]
  }
  var result = try parseJSONQuotes(
    JSONSerialization.data(withJSONObject: records),
    properties: ["GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close"])
  result.source = "Alpha Vantage"
  return result
}

public func parseEODQuotes(_ data: Data) throws -> QuoteResult {
  var result = try parseJSONQuotes(
    data, properties: ["GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close"])
  result.source = "EOD Historical Data"
  return result
}

private actor ProviderRequestSchedule {
  static let shared = ProviderRequestSchedule()
  private var nextAlphaVantage = Date.distantPast
  func reserveAlphaVantage() async throws {
    let slot = max(Date(), nextAlphaVantage)
    nextAlphaVantage = slot.addingTimeInterval(60 / 4.5)
    let delay = slot.timeIntervalSinceNow
    if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
    try Task.checkCancellation()
  }
}

final class APIQuoteRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    // Provider keys are never forwarded to another URL by redirects.
    completionHandler(nil)
  }
}

public func downloadAPIQuotes(for security: Security, from: String, apiKey: String?) async throws
  -> QuoteResult
{
  guard let key = apiKey, !key.isEmpty else {
    throw MarketDataError.invalid(
      "Bitte unter Einstellungen den API-Schlüssel für diesen Kursanbieter hinterlegen.")
  }
  guard let ticker = security.ticker, !ticker.isEmpty else {
    throw MarketDataError.invalid("Für den Kursabruf fehlt das Tickersymbol.")
  }
  let alpha = security.feed == "ALPHAVANTAGE"
  var url: URLComponents
  if alpha {
    try await ProviderRequestSchedule.shared.reserveAlphaVantage()
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyy-MM-dd"
    let recent = format.date(from: from).map { Date().timeIntervalSince($0) < 80 * 86400 } ?? false
    url = URLComponents(string: "https://www.alphavantage.co/query")!
    url.queryItems = [
      .init(name: "function", value: "TIME_SERIES_DAILY"), .init(name: "symbol", value: ticker),
      .init(name: "apikey", value: key), .init(name: "datatype", value: "csv"),
      .init(name: "outputsize", value: recent ? "compact" : "full"),
    ]
  } else {
    guard security.feed == "EODHISTORICALDATA" else {
      throw MarketDataError.invalid("Unbekannter API-Kursanbieter.")
    }
    url = URLComponents(string: "https://eodhd.com")!
    url.path = "/api/eod/" + ticker
    url.queryItems = [
      .init(name: "api_token", value: key), .init(name: "fmt", value: "json"),
      .init(name: "period", value: "d"), .init(name: "from", value: from),
    ]
  }
  let configuration = URLSessionConfiguration.ephemeral
  configuration.httpCookieStorage = nil
  let session = URLSession(
    configuration: configuration, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  var request = URLRequest(url: url.url!)
  request.timeoutInterval = 35
  let data: Data
  let response: URLResponse
  do {
    (data, response) = try await boundedResponse(
      for: request, session: session, limit: 20 * 1024 * 1024)
  } catch is CancellationError { throw CancellationError() } catch {
    throw MarketDataError.invalid(
      "Die Anfrage beim Kursanbieter ist fehlgeschlagen. Bitte Verbindung und API-Einstellungen prüfen."
    )
  }
  guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
    throw MarketDataError.invalid(
      "Der Kursanbieter hat die Anfrage abgelehnt. Bitte API-Schlüssel, Tarif und Abruflimit prüfen."
    )
  }
  return alpha ? try parseAlphaVantageQuotes(data) : try parseEODQuotes(data)
}
