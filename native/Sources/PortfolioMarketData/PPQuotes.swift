import Foundation
import PortfolioCore

public func ppQuoteRequiresAuthentication(_ ticker: String) -> Bool {
  ![
    "AMZN", "NVD.F", "MBG.DE", "DTG.DE", "IQQY.DE", "SXRS.DE", "EUNH.DE", "IQQN.DE", "X014.DE",
    "IQQE.DE",
  ].contains(ticker)
}

public func parsePPQuotes(_ data: Data) throws -> QuoteResult {
  guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let status = json["s"] as? String
  else { throw MarketDataError.invalid("Der PP-Kursdienst hat kein lesbares Ergebnis geliefert.") }
  if status == "no_data" {
    return QuoteResult(
      prices: [], warnings: ["Für diesen Zeitraum sind keine Kurse verfügbar."],
      source: "Portfolio Performance")
  }
  guard status == "ok", let times = json["t"] as? [NSNumber], let closes = json["c"] as? [Any],
    times.count == closes.count
  else { throw MarketDataError.invalid("Die Antwort des PP-Kursdienstes ist unvollständig.") }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  var prices: [String: Price] = [:]
  for (time, close) in zip(times, closes) {
    guard let close = close as? NSNumber, var value = Decimal(string: close.stringValue), value > 0
    else { continue }
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, 8, .plain)
    let day = format.string(from: Date(timeIntervalSince1970: time.doubleValue))
    prices[day] = Price(date: day, value: NSDecimalNumber(decimal: rounded).stringValue)
  }
  return QuoteResult(
    prices: prices.values.sorted { $0.date < $1.date }, source: "Portfolio Performance")
}

public func downloadPPQuotes(for security: Security, from: String, accessToken: String?)
  async throws -> QuoteResult
{
  guard let ticker = security.ticker, !ticker.isEmpty else {
    throw MarketDataError.invalid("Für den Kursabruf fehlt das Tickersymbol.")
  }
  let authenticated = ppQuoteRequiresAuthentication(ticker)
  guard !authenticated || accessToken != nil else {
    throw MarketDataError.invalid(
      "Bitte unter Einstellungen mit der Portfolio Performance ID anmelden.")
  }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  guard var start = format.date(from: from) else {
    throw MarketDataError.invalid("Ungültiger Beginn der Kurshistorie.")
  }
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  start = calendar.date(
    byAdding: .day, value: -((calendar.component(.weekday, from: start) + 5) % 7), to: start)!
  var url = URLComponents(
    string: PPOAuth.resource + (authenticated ? "/v1/candle" : "/sample/v1/candle"))!
  url.queryItems = [
    .init(name: "symbol", value: ticker),
    .init(name: "from", value: String(Int(start.timeIntervalSince1970))),
    .init(name: "to", value: String(Int(calendar.startOfDay(for: Date()).timeIntervalSince1970))),
  ]
  var request = URLRequest(url: url.url!)
  request.timeoutInterval = 35
  request.setValue(
    "Vermoegen/0.1 (PortfolioPerformance-compatible)", forHTTPHeaderField: "User-Agent")
  if authenticated, let accessToken {
    request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
  }
  let configuration = URLSessionConfiguration.ephemeral
  let session = URLSession(
    configuration: configuration, delegate: PPQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.finishTasksAndInvalidate() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse else {
    throw MarketDataError.invalid("Keine Antwort vom PP-Kursdienst.")
  }
  switch response.statusCode {
  case 200: break
  case 401:
    throw MarketDataError.invalid(
      "Die PP-Anmeldung ist abgelaufen. Bitte unter Einstellungen erneut anmelden.")
  case 403, 404:
    throw MarketDataError.invalid("Das Symbol ist für diesen PP-Zugang nicht verfügbar.")
  case 429:
    throw MarketDataError.invalid(
      "Der PP-Kursdienst begrenzt Anfragen. Bitte in einer Minute erneut versuchen.")
  default:
    throw MarketDataError.invalid(
      "Der PP-Kursdienst ist momentan nicht erreichbar (\(response.statusCode)).")
  }
  guard data.count <= 20 * 1024 * 1024 else {
    throw MarketDataError.invalid("Die Kursantwort ist zu groß.")
  }
  return try parsePPQuotes(data)
}

private final class PPQuoteRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    // Bearer tokens may only be sent to the configured PP API origin.
    completionHandler(nil)
  }
}
