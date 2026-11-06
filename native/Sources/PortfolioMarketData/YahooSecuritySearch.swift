// SPDX-License-Identifier: EPL-1.0
// Query and aggregation rules follow PP 0.90.0 YahooSearchProvider/YahooSymbolSearch.
import Foundation

/// Lookup has precedence for a symbol. Identical rows within one response are collapsed by
/// the shared parser to keep selectable identities unique. No missing metadata is inferred.
public func aggregateYahooSecuritySearch(
  lookup: [SecuritySearchResult], symbols: [SecuritySearchResult], warnings: [String] = []
) -> SecuritySearchResponse {
  let existingSymbols = Set(lookup.map(\.symbol))
  let results = lookup + symbols.filter { !existingSymbols.contains($0.symbol) }
  return SecuritySearchResponse(results: results, warnings: warnings,
    moreResultsAvailable: results.count >= 10)
}

/// Both endpoints are public. Partial results are usable only with a visible warning;
/// cancellation never becomes a partial-success response. Credentials are never accepted.
public func searchYahooSecurities(query: String, transport: SearchTransport? = nil)
  async throws -> SecuritySearchResponse
{
  let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !query.isEmpty, query.utf8.count <= 256,
    query.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
  else {
    throw MarketDataError.invalid(
      "Bitte einen Suchtext mit höchstens 256 UTF-8-Bytes ohne Steuerzeichen eingeben.")
  }
  try Task.checkCancellation()
  let configuration = URLSessionConfiguration.ephemeral
  configuration.httpCookieStorage = nil
  configuration.httpShouldSetCookies = false
  configuration.urlCredentialStorage = nil
  let session = URLSession(configuration: configuration,
    delegate: SecuritySearchRedirectGuard(), delegateQueue: nil)
  defer { session.finishTasksAndInvalidate() }
  let fetch: SearchTransport = transport ?? { request in
    let (data, response) = try await boundedResponse(for: request, session: session,
      limit: 2 * 1024 * 1024)
    guard let response = response as? HTTPURLResponse else {
      throw MarketDataError.invalid("Keine Antwort des Suchanbieters.")
    }
    return SearchTransportResponse(data: data, statusCode: response.statusCode)
  }
  var groups: [[SecuritySearchResult]] = []
  var warnings: [String] = []
  var succeeded = 0
  for endpoint in ["lookup", "search"] {
    try Task.checkCancellation()
    var url = URLComponents(string: "https://query2.finance.yahoo.com/v1/finance/\(endpoint)")!
    if endpoint == "lookup" {
      url.queryItems = [
        .init(name: "formatted", value: "true"), .init(name: "lang", value: "de-DE"),
        .init(name: "region", value: "DE"), .init(name: "query", value: query),
        .init(name: "type", value: "all"), .init(name: "count", value: "25"),
        .init(name: "start", value: "0"), .init(name: "corsDomain", value: "de.finance.yahoo.com"),
      ]
    } else {
      url.queryItems = [
        .init(name: "q", value: query), .init(name: "region", value: "DE"),
        .init(name: "lang", value: "de-DE"), .init(name: "quotesCount", value: "6"),
        .init(name: "newsCount", value: "0"), .init(name: "enableFuzzyQuery", value: "false"),
        .init(name: "quotesQueryId", value: "tss_match_phrase_query"),
        .init(name: "multiQuoteQueryId", value: "multi_quote_single_token_query"),
        .init(name: "newsQueryId", value: "news_cie_vespa"), .init(name: "enableCb", value: "false"),
        .init(name: "enableNavLinks", value: "false"),
        .init(name: "enableEnhancedTrivialQuery", value: "false"),
      ]
    }
    var request = URLRequest(url: url.url!)
    request.timeoutInterval = 25
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) PortfolioWorkbench/0.1",
      forHTTPHeaderField: "User-Agent")
    let title = endpoint == "lookup" ? "Yahoo-Katalogsuche" : "Yahoo-Symbolsuche"
    var failureMessage = "Netzwerkanfrage fehlgeschlagen. Bitte später erneut versuchen."
    do {
      let response = try await fetch(request)
      try Task.checkCancellation()
      failureMessage = "Die Suchantwort ist zu groß."
      guard response.data.count <= 2 * 1024 * 1024 else {
        throw MarketDataError.invalid(failureMessage)
      }
      guard response.statusCode == 200 else {
        failureMessage = response.statusCode == 429
          ? "Anfragelimit erreicht. Bitte später erneut suchen."
          : "Dienst momentan nicht verfügbar (\(response.statusCode))."
        throw MarketDataError.invalid(failureMessage)
      }
      failureMessage = "Die Suchantwort ist unvollständig oder nicht lesbar."
      let results = try parseYahooSecuritySearch(response.data)
      try Task.checkCancellation()
      groups.append(results)
      succeeded += 1
    } catch {
      try Task.checkCancellation()
      if error is CancellationError || (error as? URLError)?.code == .cancelled {
        throw CancellationError()
      }
      if case MarketDataError.responseTooLarge = error {
        failureMessage = "Die Suchantwort ist zu groß."
      }
      // Transport error descriptions may contain the complete query URL or provider body.
      warnings.append("\(title): \(failureMessage)")
      groups.append([])
    }
  }
  try Task.checkCancellation()
  guard succeeded > 0 else { throw MarketDataError.invalid(warnings.joined(separator: "\n")) }
  return aggregateYahooSecuritySearch(lookup: groups[0], symbols: groups[1], warnings: warnings)
}
