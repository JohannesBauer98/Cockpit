import Foundation
import PortfolioCore

#if canImport(FoundationXML)
  import FoundationXML
#endif

private func htmlNumber(_ source: String) -> Decimal? {
  var text = source.trimmingCharacters(in: .whitespacesAndNewlines)
  text = text.replacingOccurrences(
    of: #"[€$£\s\u00a0']|EUR|USD|GBP|CHF"#, with: "", options: .regularExpression)
  if let comma = text.lastIndex(of: ","), let dot = text.lastIndex(of: ".") {
    text =
      comma > dot
      ? text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
      : text.replacingOccurrences(of: ",", with: "")
  } else if text.contains(",") {
    text = text.replacingOccurrences(of: ",", with: ".")
  }
  guard text.range(of: #"^\d+(\.\d+)?$"#, options: .regularExpression) != nil,
    let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value > 0
  else { return nil }
  return value
}
private func htmlDate(_ source: String, format: String?) -> String? {
  let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.calendar = Calendar(identifier: .gregorian)
  formatter.timeZone = TimeZone(secondsFromGMT: 0)
  formatter.isLenient = false
  for candidate in format.map({ [$0] }) ?? [
    "yyyy-MM-dd", "dd.MM.yyyy", "d.M.yyyy", "MMM d, yyyy", "d MMM yyyy",
  ] {
    formatter.dateFormat = candidate
    if let date = formatter.date(from: text) {
      formatter.dateFormat = "yyyy-MM-dd"
      return formatter.string(from: date)
    }
  }
  return nil
}

/// Parse static HTML tables only. Scripts are neither loaded nor executed.
public func parseHTMLQuotes(
  _ data: Data, dateColumn: Int? = nil, priceColumn: Int? = nil, dateFormat: String? = nil,
  now: Date = Date()
) throws -> QuoteResult {
  try Task.checkCancellation()
  guard data.count <= 20 * 1024 * 1024,
    var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
    !text.uppercased().contains("<!ENTITY")
  else { throw MarketDataError.invalid("Die HTML-Kursdatei ist ungültig.") }
  text = text.replacingOccurrences(
    of: #"<!DOCTYPE[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
  let document = try XMLDocument(
    xmlString: text, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever])
  try Task.checkCancellation()
  // Bound the whole document, including nested tables and custom-column mode.
  let tables = try document.nodes(forXPath: "//table")
  guard tables.count <= 1000, try document.nodes(forXPath: "//tr").count <= 200_000 else {
    throw MarketDataError.invalid("Die HTML-Kursdatei enthält zu viele Tabellen oder Zeilen.")
  }
  if dateColumn == nil, priceColumn == nil, dateFormat == nil,
    let original = try parseOriginalHTMLTable(document, now: now) { return original }
  var candidates: [[Price]] = []
  for table in tables {
    try Task.checkCancellation()
    let rows = try table.nodes(forXPath: ".//tr")
    var dateIndex = dateColumn
    var priceIndex = priceColumn
    var prices: [Price] = []
    for (rowIndex, row) in rows.enumerated() {
      if rowIndex % 1024 == 0 { try Task.checkCancellation() }
      let cells = try row.nodes(forXPath: "./td|./th").map {
        $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      }
      guard cells.count >= 2 else { continue }
      if dateIndex == nil {
        dateIndex = cells.firstIndex { ["datum", "date", "zeitpunkt"].contains($0.lowercased()) }
      }
      if priceIndex == nil {
        priceIndex = cells.firstIndex {
          ["schluss", "schlusskurs", "close", "closing price", "kurs", "price", "nav"].contains(
            $0.lowercased())
        }
      }
      let rowDateIndex = dateIndex ?? cells.firstIndex { htmlDate($0, format: dateFormat) != nil }
      guard let index = rowDateIndex, index >= 0, index < cells.count,
        let date = htmlDate(cells[index], format: dateFormat)
      else { continue }
      let rowPriceIndex: Int?
      if let priceIndex {
        rowPriceIndex = priceIndex
      } else {
        let numeric = cells.indices.filter { $0 != index && htmlNumber(cells[$0]) != nil }
        rowPriceIndex = numeric.count == 1 ? numeric[0] : nil
      }
      guard let valueIndex = rowPriceIndex, valueIndex >= 0, valueIndex < cells.count,
        var value = htmlNumber(cells[valueIndex])
      else { continue }
      var rounded = Decimal()
      NSDecimalRound(&rounded, &value, 8, .plain)
      prices.append(Price(date: date, value: NSDecimalNumber(decimal: rounded).stringValue))
    }
    if !prices.isEmpty { candidates.append(prices) }
  }
  guard candidates.count == 1 else {
    throw MarketDataError.invalid(
      candidates.isEmpty
        ? "Keine eindeutige HTML-Kurstabelle erkannt. Datum und Schlusskurs müssen als Spalten erkennbar sein."
        : "Mehrere HTML-Kurstabellen erkannt. Bitte eine eindeutige Datenquelle verwenden.")
  }
  let prices = Dictionary(candidates[0].map { ($0.date, $0) }, uniquingKeysWith: { _, new in new })
    .values.sorted { $0.date < $1.date }
  try Task.checkCancellation()
  return QuoteResult(prices: prices, source: "HTML-Kurstabelle")
}

private final class QuoteRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard request.url?.scheme == "https", request.url?.host == task.originalRequest?.url?.host
    else {
      completionHandler(nil)
      return
    }
    completionHandler(request)
  }
}
func downloadPublicQuoteDocument(_ text: String) async throws -> Data {
  guard let url = URL(string: text), url.scheme == "https",
    let host = url.host?.lowercased(), url.user == nil, url.password == nil
  else {
    throw MarketDataError.invalid(
      "Die HTML-Kursquelle benötigt eine öffentliche HTTPS-Adresse ohne eingebettete Zugangsdaten.")
  }
  guard host != "localhost", !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
    host.range(
      of: #"^(127\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.|0\.|\[?::1)"#,
      options: .regularExpression) == nil
  else {
    throw MarketDataError.invalid("Lokale Netzwerkadressen sind als Kursquelle nicht zugelassen.")
  }
  let session = URLSession(
    configuration: .ephemeral, delegate: QuoteRedirectPolicy(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  var request = URLRequest(url: url)
  request.timeoutInterval = 35
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard (response as? HTTPURLResponse)?.statusCode == 200 else {
    throw MarketDataError.invalid("Die HTML-Kursquelle ist nicht erreichbar.")
  }
  return data
}
public func downloadHTMLQuotes(for security: Security) async throws -> QuoteResult {
  guard let url = security.feedUrl else {
    throw MarketDataError.invalid("Die HTML-Kursquelle benötigt eine HTTPS-Adresse.")
  }
  let data = try await downloadPublicQuoteDocument(url)
  return try parseHTMLQuotes(
    data, dateColumn: security.feedProperties?["DATE_COLUMN"].flatMap(Int.init),
    priceColumn: security.feedProperties?["PRICE_COLUMN"].flatMap(Int.init),
    dateFormat: security.feedProperties?["DATE_FORMAT"])
}
