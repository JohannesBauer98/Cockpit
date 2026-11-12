// SPDX-License-Identifier: EPL-1.0
// Field rules: PP 0.90.0 YahooSymbolSearch.Result, PortfolioPerformanceSearchProvider.Result,
// SecurityType. Independent native implementation; no Java/runtime dependency.
import Foundation
import PortfolioCore

public struct SecuritySearchResult: Codable, Sendable, Equatable, Identifiable {
  /// The actual quote-feed ID to use if this listing is selected.
  public var provider: String
  public var symbol: String
  public var name: String
  public var currency: String?
  public var isin: String?
  public var wkn: String?
  public var exchange: String?
  public var securityType: String?
  public var feedURL: String?
  public var feedProperties: [String: String]?
  public var latest: Price?
  public var latestDetails: LatestQuoteDetails?
  public var latestFeed: String?
  public var id: String {
    [
      provider, symbol, exchange ?? "", currency ?? "", isin ?? "",
      feedProperties?["COINGECKOCOINID"] ?? "",
    ].map { "\($0.utf8.count):\($0)" }.joined()
  }
  public init(
    provider: String, symbol: String, name: String, currency: String? = nil,
    isin: String? = nil, wkn: String? = nil, exchange: String? = nil, securityType: String? = nil,
    feedURL: String? = nil, feedProperties: [String: String]? = nil,
    latest: Price? = nil, latestDetails: LatestQuoteDetails? = nil, latestFeed: String? = nil
  ) {
    self.provider = provider
    self.symbol = symbol
    self.name = name
    self.currency = currency
    self.isin = isin
    self.wkn = wkn
    self.exchange = exchange
    self.securityType = securityType
    self.feedURL = feedURL
    self.feedProperties = feedProperties
    self.latest = latest
    self.latestDetails = latestDetails
    self.latestFeed = latestFeed
  }
}

func searchText(_ value: Any?) -> String? {
  guard let value = value as? String else { return nil }
  let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
  return text.isEmpty ? nil : text
}
func searchType(_ value: String?) -> String? {
  guard let value else { return nil }
  let types = [
    "bond": "Anleihe", "closed-end fund": "geschlossener Fonds",
    "common": "Aktie", "common stock": "Aktie", "currency": "Währung",
    "digital currency": "Kryptowährung", "cryptocurrency": "Kryptowährung",
    "crypto": "Kryptowährung",
    "etf": "ETF", "etc": "ETC", "exchange-traded note": "ETN", "equity": "Aktie",
    "fund": "Fonds", "future": "Future", "index": "Index", "mutual fund": "offener Fonds",
    "mutualfund": "offener Fonds", "new york registered shares": "Aktie",
    "physical currency": "Währung", "preferred stock": "Vorzugsaktien",
    "real estate investment trust (reit)": "REIT", "reit": "REIT", "warrant": "Optionsschein",
    "commodity": "Rohstoffe",
  ]
  return types[value.lowercased()] ?? value
}
func searchCurrency(_ value: Any?) -> String? {
  guard let value = searchText(value),
    value.range(of: "^[A-Za-z]{3}$", options: .regularExpression) != nil
  else { return nil }
  // GBp is deliberately retained: selecting an actual security currency is a separate user action.
  return value
}
func uniqueSearchResults(_ rows: [SecuritySearchResult]) -> [SecuritySearchResult] {
  var seen = Set<String>()
  return rows.filter { seen.insert($0.id).inserted }
}
private func searchJSON(_ data: Data) throws -> Any {
  guard data.count <= 2 * 1024 * 1024 else {
    throw MarketDataError.invalid("Die Suchantwort ist zu groß.")
  }
  do { return try JSONSerialization.jsonObject(with: data) } catch {
    throw MarketDataError.invalid("Der Suchanbieter hat kein lesbares JSON geliefert.")
  }
}

/// Parses Yahoo symbol-search and lookup responses; unknown currency stays nil.
public func parseYahooSecuritySearch(_ data: Data) throws -> [SecuritySearchResult] {
  guard let json = try searchJSON(data) as? [String: Any] else {
    throw MarketDataError.invalid("Yahoo hat keine gültige Suchantwort geliefert.")
  }
  if let finance = json["finance"] as? [String: Any],
    let error = finance["error"], !(error is NSNull) {
    throw MarketDataError.invalid("Yahoo meldet einen Fehler bei der Suche.")
  }
  let rows: [Any]
  if let quotes = json["quotes"] as? [Any] {
    rows = quotes
  } else if let finance = json["finance"] as? [String: Any],
    let results = finance["result"] as? [[String: Any]]
  {
    if results.isEmpty { rows = [] }
    else if let documents = results.first?["documents"] as? [Any] { rows = documents }
    else { throw MarketDataError.invalid("Yahoo-Suchergebnisse sind unvollständig.") }
  } else {
    throw MarketDataError.invalid(
      "Yahoo-Suchergebnisse fehlen oder der Dienst meldet einen Fehler.")
  }
  let results = rows.compactMap { entry -> SecuritySearchResult? in
    guard let row = entry as? [String: Any], let symbol = searchText(row["symbol"]) else {
      return nil
    }
    let name =
      searchText(row["name"]) ?? searchText(row["longname"]) ?? searchText(row["shortname"])
      ?? searchText(row["shortName"]) ?? symbol
    return SecuritySearchResult(
      provider: "YAHOO", symbol: symbol, name: name,
      currency: searchCurrency(row["currency"]), isin: searchText(row["isin"]),
      wkn: searchText(row["wkn"]),
      exchange: searchText(row["exchDisp"]) ?? searchText(row["exchange"]),
      securityType: searchType(searchText(row["typeDisp"]) ?? searchText(row["quoteType"])))
  }
  return uniqueSearchResults(results)
}

/// Flattens PP instruments into individually selectable exchange listings.
public func parsePPSecuritySearch(_ data: Data) throws -> [SecuritySearchResult] {
  guard let rows = try searchJSON(data) as? [Any] else {
    throw MarketDataError.invalid("Portfolio Performance hat keine gültige Suchantwort geliefert.")
  }
  let priorities = ["XNAS", "XNYS", "OOTC", "XETR", "XSWX", "XLON"]
  func ordered(_ left: SecuritySearchResult, _ right: SecuritySearchResult) -> Bool {
    let a = left.exchange.flatMap { priorities.firstIndex(of: $0) } ?? priorities.count
    let b = right.exchange.flatMap { priorities.firstIndex(of: $0) } ?? priorities.count
    if a != b { return a < b }
    if left.exchange == nil { return false }
    if right.exchange == nil { return true }
    return left.exchange! < right.exchange!
  }
  var results: [SecuritySearchResult] = []
  for entry in rows {
    guard let row = entry as? [String: Any], let provider = searchText(row["provider"]),
      let markets = row["markets"] as? [Any]
    else { continue }
    let listings = try markets.compactMap { entry -> SecuritySearchResult? in
      guard let market = entry as? [String: Any], let symbol = searchText(market["symbol"]) else {
        return nil
      }
      if let properties = market["properties"], !(properties is NSNull),
        !(properties is [String: String])
      {
        throw MarketDataError.invalid(
          "Die Suchantwort enthält eine unlesbare Kursquellen-Konfiguration.")
      }
      return SecuritySearchResult(
        provider: provider, symbol: symbol,
        name: searchText(row["description"]) ?? symbol,
        currency: searchCurrency(market["currency"]),
        isin: searchText(row["isin"]), wkn: searchText(row["wkn"]),
        exchange: searchText(market["exchange"]),
        securityType: searchType(searchText(row["type"])), feedURL: searchText(market["url"]),
        feedProperties: market["properties"] as? [String: String])
    }.sorted(by: ordered)
    results.append(contentsOf: listings)
  }
  return uniqueSearchResults(results)
}

final class SecuritySearchRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

/// Complete-result convenience API. Use searchSecuritiesResponse to display qualified
/// partial results. The optional token is never sent to public search.
public func searchSecurities(
  query: String, provider: String = "YAHOO", accessToken: String? = nil, apiKey: String? = nil
)
  async throws -> [SecuritySearchResult]
{
  let response = try await searchSecuritiesResponse(query: query, provider: provider,
    accessToken: accessToken, apiKey: apiKey)
  guard response.warnings.isEmpty else {
    throw MarketDataError.invalid(response.warnings.joined(separator: "\n"))
  }
  return response.results
}

public struct SecuritySearchResponse: Sendable, Equatable {
  public var results: [SecuritySearchResult]
  public var warnings: [String]
  public var moreResultsAvailable: Bool
  public init(results: [SecuritySearchResult], warnings: [String] = [], moreResultsAvailable: Bool = false) {
    self.results = results
    self.warnings = warnings
    self.moreResultsAvailable = moreResultsAvailable
  }
}

public func searchSecuritiesResponse(
  query: String, provider: String = "YAHOO", accessToken: String? = nil, apiKey: String? = nil
) async throws -> SecuritySearchResponse {
  if provider == "YAHOO" { return try await searchYahooSecurities(query: query) }
  if provider != "YAHOO" && provider != "PP" {
    return SecuritySearchResponse(results:
      try await searchAdditionalSecurities(query: query, provider: provider, apiKey: apiKey))
  }
  let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !query.isEmpty, query.utf8.count <= 256,
    query.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
  else {
    throw MarketDataError.invalid(
      "Bitte einen Suchtext mit höchstens 256 UTF-8-Bytes ohne Steuerzeichen eingeben.")
  }
  var url: URLComponents
  switch provider {
  case "PP":
    url = URLComponents(string: "https://api.portfolio-performance.info/v1/search")!
    url.queryItems = [.init(name: "q", value: query)]
  default:
    throw MarketDataError.invalid("Dieser Suchanbieter ist noch nicht unterstützt: \(provider)")
  }
  try Task.checkCancellation()
  var request = URLRequest(url: url.url!)
  request.timeoutInterval = 25
  request.setValue("application/json", forHTTPHeaderField: "Accept")
  request.setValue(
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) PortfolioWorkbench/0.1",
    forHTTPHeaderField: "User-Agent")
  let configuration = URLSessionConfiguration.ephemeral
  configuration.httpCookieStorage = nil
  configuration.httpShouldSetCookies = false
  configuration.urlCredentialStorage = nil
  let session = URLSession(
    configuration: configuration, delegate: SecuritySearchRedirectGuard(), delegateQueue: nil)
  defer { session.finishTasksAndInvalidate() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 2 * 1024 * 1024)
  guard let response = response as? HTTPURLResponse else {
    throw MarketDataError.invalid("Keine Antwort des Suchanbieters.")
  }
  guard response.statusCode == 200 else {
    if response.statusCode == 429 {
      throw MarketDataError.invalid(
        "Der Suchanbieter begrenzt Anfragen. Bitte später erneut suchen.")
    }
    throw MarketDataError.invalid(
      "Der Suchanbieter ist momentan nicht verfügbar (\(response.statusCode)).")
  }
  try Task.checkCancellation()
  return SecuritySearchResponse(results: try parsePPSecuritySearch(data))
}
