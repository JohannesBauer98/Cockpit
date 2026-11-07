import ReferenceCases
import Foundation
import PortfolioMarketData

private struct YahooSearchCases: Decodable {
  struct Case: Decodable { var id: String; var query: String; var lookup: String; var symbols: String }
  var cases: [Case]
}
private struct YahooSearchGoldens: Decodable {
  struct Row: Decodable {
    var provider: String; var symbol: String; var name: String?
    var currency: String?; var isin: String?; var wkn: String?; var exchange: String?; var securityType: String?
    var native: SecuritySearchResult {
      SecuritySearchResult(provider: provider, symbol: symbol, name: name ?? symbol,
        currency: currency, isin: isin, wkn: wkn, exchange: exchange, securityType: securityType)
    }
  }
  struct Request: Decodable { var host: String; var path: String; var parameters: [String: String] }
  struct Case: Decodable {
    var id: String; var results: [Row]; var moreResultsAvailable: Bool
    var requests: [Request]
  }
  var cases: [Case]
}
private actor YahooSearchScript {
  enum Step: Sendable {
    case reply(String, Int)
    case error
    case oversizedStream
    case cancel
    case urlCancel
    case cancelAfterReply
  }
  var steps: [Step]
  var requests: [URLRequest] = []
  init(_ steps: [Step]) { self.steps = steps }
  func fetch(_ request: URLRequest) throws -> SearchTransportResponse {
    requests.append(request)
    guard !steps.isEmpty else { throw URLError(.badServerResponse) }
    switch steps.removeFirst() {
    case .reply(let body, let code): return SearchTransportResponse(data: Data(body.utf8), statusCode: code)
    case .error: throw MarketDataError.invalid("secret-query-and-provider-body")
    case .oversizedStream: throw MarketDataError.responseTooLarge
    case .cancel: throw CancellationError()
    case .urlCancel: throw URLError(.cancelled)
    case .cancelAfterReply:
      withUnsafeCurrentTask { $0?.cancel() }
      return SearchTransportResponse(data: Data(#"{"quotes":[]}"#.utf8), statusCode: 200)
    }
  }
}

func runYahooSearchChecks() async throws -> Int {
  let root = CheckPaths.repository
  var count = 0
  func check(_ value: Bool, _ label: String) throws { try require(value, label); count += 1 }
  var files = [(ReferenceCase(id: "market/yahoo-search-aggregation").file("metadata/yahoo-search-aggregation.json"),
    ReferenceCase(id: "market/yahoo-search-aggregation").file("oracle/yahoo-search-aggregation"))]
  let env = ProcessInfo.processInfo.environment
  if let cases = env["PP_YAHOO_SEARCH_CASES"], let oracle = env["PP_YAHOO_SEARCH_ORACLE"] {
    files.append((URL(fileURLWithPath: cases), URL(fileURLWithPath: oracle)))
  }
  for (input, expected) in files {
    let cases = try JSONDecoder().decode(YahooSearchCases.self, from: Data(contentsOf: input))
    let oracle = try JSONDecoder().decode(YahooSearchGoldens.self, from: Data(contentsOf: expected))
    for item in cases.cases {
      guard let golden = oracle.cases.first(where: { $0.id == item.id }) else {
        throw CheckFailure(description: "Missing original Yahoo aggregation case")
      }
      let script = YahooSearchScript([.reply(item.lookup, 200), .reply(item.symbols, 200)])
      let response = try await searchYahooSecurities(query: item.query) { try await script.fetch($0) }
      try check(response.results == golden.results.map(\.native),
        "Actual PP Yahoo aggregation and metadata; missing original name displays ticker: \(item.id)")
      try check(response.moreResultsAvailable == golden.moreResultsAvailable,
        "PP more-results threshold follows aggregation: \(item.id)")
      try check(response.warnings.isEmpty, "Both valid Yahoo endpoints complete without warning")
      let requests = await script.requests
      try check(requests.count == 2, "Yahoo calls both endpoints once")
      for (request, original) in zip(requests, golden.requests) {
        let url = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let params = Dictionary(uniqueKeysWithValues: (url.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        try check(url.scheme == "https" && url.host == original.host && url.path == original.path
          && params == original.parameters, "Yahoo request shape equals original, including escaped query")
        try check(request.httpMethod == "GET" && request.httpBody == nil
          && request.value(forHTTPHeaderField: "Authorization") == nil
          && request.value(forHTTPHeaderField: "Cookie") == nil,
          "Yahoo search carries no credential, cookie or portfolio body")
      }
    }
  }
  let lookup = #"{"finance":{"result":[{"documents":[{"symbol":"A","shortName":"A"}]}]}}"#
  let symbols = #"{"quotes":[{"symbol":"B","shortName":"B"}]}"#
  for (steps, symbol, warning) in [
    ([YahooSearchScript.Step.reply("private-body", 401), .reply(symbols, 200)], "B", "401"),
    ([.reply(lookup, 200), .reply("private-body", 429)], "A", "Anfragelimit"),
    ([.reply("not-json-private-body", 200), .reply(symbols, 200)], "B", "nicht lesbar"),
    ([.error, .reply(symbols, 200)], "B", "Netzwerk"),
    ([.reply(lookup, 200), .error], "A", "Netzwerk"),
    ([.oversizedStream, .reply(symbols, 200)], "B", "zu groß"),
    ([.reply(#"{"finance":{"error":{"message":"private-body"},"result":[{"documents":[{"symbol":"UNTRUSTED"}]}]}}"#, 200), .reply(symbols, 200)], "B", "nicht lesbar"),
    ([.reply(String(repeating: "x", count: 2 * 1024 * 1024 + 1), 200), .reply(symbols, 200)], "B", "zu groß"),
  ] {
    let script = YahooSearchScript(steps)
    let response = try await searchYahooSecurities(query: "AAPL") { try await script.fetch($0) }
    try check(response.results.map(\.symbol) == [symbol] && response.warnings.count == 1
      && response.warnings[0].contains(warning), "Partial Yahoo success is visible and preserves valid rows")
    try check(!response.warnings.joined().contains("private-body")
      && !response.warnings.joined().contains("secret-query"), "Yahoo error text cannot reveal transport data")
  }
  let empty = YahooSearchScript([.error, .reply(#"{"quotes":[]}"#, 200)])
  let partialEmpty = try await searchYahooSecurities(query: "A") { try await empty.fetch($0) }
  try check(partialEmpty.results.isEmpty && partialEmpty.warnings.count == 1,
    "Empty partial result remains qualified")
  let failed = YahooSearchScript([.reply("secret-query", 503), .error])
  var rejected = false
  do { _ = try await searchYahooSecurities(query: "A") { try await failed.fetch($0) } }
  catch { rejected = error.localizedDescription.contains("Yahoo-Katalogsuche")
      && error.localizedDescription.contains("Yahoo-Symbolsuche")
      && !error.localizedDescription.contains("secret-query") }
  try check(rejected, "Both failures throw with both endpoint identities and no raw body")
  for query in ["", String(repeating: "é", count: 129), "A\nB", "A\u{0000}B"] {
    let script = YahooSearchScript([])
    rejected = false
    do { _ = try await searchYahooSecurities(query: query) { try await script.fetch($0) } }
    catch { rejected = true }
    let requests = await script.requests
    try check(rejected && requests.isEmpty, "Invalid Yahoo query rejected before HTTP")
  }
  for step in [YahooSearchScript.Step.cancel, .urlCancel, .cancelAfterReply] {
    let script = YahooSearchScript([step, .reply(symbols, 200)])
    let task = Task { try await searchYahooSecurities(query: "A") { try await script.fetch($0) } }
    rejected = false
    do { _ = try await task.value } catch { rejected = error is CancellationError }
    let requests = await script.requests
    try check(rejected && requests.count == 1, "Cancellation is not converted into partial Yahoo success")
  }
  let script = YahooSearchScript([])
  let task = Task {
    withUnsafeCurrentTask { $0?.cancel() }
    return try await searchYahooSecurities(query: "A") { try await script.fetch($0) }
  }
  rejected = false
  do { _ = try await task.value } catch { rejected = error is CancellationError }
  let requests = await script.requests
  try check(rejected && requests.isEmpty, "Precancelled Yahoo request performs no HTTP")
  return count
}

struct YahooSearchCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.yahoosearch"
  static func run() async throws -> Int { try await runYahooSearchChecks() }
}
