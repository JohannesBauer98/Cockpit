import ReferenceCases
import Foundation
import PortfolioMarketData

private struct SearchFixtureSet: Decodable {
  struct Case: Decodable { var id: String; var provider: String; var body: String }
  var cases: [Case]
}
private struct SearchOracleSet: Decodable {
  struct Case: Decodable { var id: String; var results: [SecuritySearchResult] }
  var cases: [Case]
}

func runSecuritySearchChecks() async throws -> Int {
  let root = CheckPaths.repository
  let fixtures = try JSONDecoder().decode(SearchFixtureSet.self,
    from: Data(contentsOf: ReferenceCase(id: "market/security-search-fixtures").file("metadata/security-search-fixtures.json")))
  let oracle = try JSONDecoder().decode(SearchOracleSet.self,
    from: Data(contentsOf: ReferenceCase(id: "market/security-search-fixtures").file("oracle/security-search-fixtures")))
  var count = 0
  func check(_ passed: Bool, _ label: String) throws { try require(passed, label); count += 1 }
  for fixture in fixtures.cases {
    let rows = try fixture.provider == "PP" ? parsePPSecuritySearch(Data(fixture.body.utf8)) : parseYahooSecuritySearch(Data(fixture.body.utf8))
    try check(rows == oracle.cases.first { $0.id == fixture.id }!.results,
      "Original search field/market/name/type/provider mapping: \(fixture.id)")
  }
  let yahoo = try parseYahooSecuritySearch(Data(fixtures.cases[0].body.utf8))
  try check(yahoo[0].currency == nil && yahoo[0].isin == nil && yahoo[0].wkn == nil,
    "Search does not infer missing currency or identifiers from ticker")
  let markets = try parsePPSecuritySearch(Data(fixtures.cases[2].body.utf8))
  try check(markets.prefix(3).map(\.exchange) == ["XNAS", "XETR", "XLON"],
    "PP markets retain original exchange priority")
  try check(markets.last?.provider == "GENERIC-JSON"
    && markets.last?.feedURL == "https://example.invalid/quotes"
    && markets.last?.feedProperties?["GENERIC-JSON-CLOSE"] == "$.rows[*].close",
    "PP selection retains actual quote feed and its configuration")
  let duplicate = Data(#"{"quotes":[{"symbol":"AAPL","name":"First"},{"symbol":"AAPL","name":"Duplicate"},{"name":"No ticker"}]}"#.utf8)
  try check(try parseYahooSecuritySearch(duplicate).map(\.name) == ["First"],
    "Duplicate listing deduplicates and missing ticker cannot be selected")
  try check(try parseYahooSecuritySearch(Data(#"{"quotes":[]}"#.utf8)).isEmpty
    && parsePPSecuritySearch(Data("[]".utf8)).isEmpty, "Valid empty search responses stay empty")
  let first = SecuritySearchResult(provider: "AB", symbol: "C", name: "One")
  let second = SecuritySearchResult(provider: "A", symbol: "BC", name: "Two")
  try check(first.id != second.id, "Stable listing ID includes unambiguous field lengths")
  for data in [Data("not-json".utf8), Data(#"{"finance":{"error":{"code":"Unauthorized"}}}"#.utf8)] {
    var rejected = false; do { _ = try parseYahooSecuritySearch(data) } catch { rejected = true }
    try check(rejected, "Malformed/provider error search response fails explicitly")
  }
  var rejected = false; do { _ = try parsePPSecuritySearch(Data("{}".utf8)) } catch { rejected = true }
  try check(rejected, "PP search requires response array")
  rejected = false
  do { _ = try parsePPSecuritySearch(Data(#"[{"provider":"GENERIC-JSON","markets":[{"symbol":"X","properties":{"path":42}}]}]"#.utf8)) } catch { rejected = true }
  try check(rejected, "Malformed feed properties cannot be silently discarded from a search result")
  rejected = false; do { _ = try parseYahooSecuritySearch(Data(repeating: 32, count: 2 * 1024 * 1024 + 1)) } catch { rejected = true }
  try check(rejected, "Search parser response size bounded")
  for (query, provider) in [("", "YAHOO"), (String(repeating: "x", count: 257), "PP"), ("AAPL\nsecret", "YAHOO"), ("AAPL", "PORTFOLIO-REPORT")] {
    rejected = false; do { _ = try await searchSecurities(query: query, provider: provider) } catch { rejected = true }
    try check(rejected, "Unsupported provider or invalid search query rejects before network")
  }
  if ProcessInfo.processInfo.environment["PP_SECURITY_SEARCH_LIVE"] == "1" {
    for (provider, query) in [("YAHOO", "AAPL"), ("PP", "Apple")] {
      let results = try await searchSecurities(query: query, provider: provider)
      try check(!results.isEmpty && results.contains { $0.name.localizedCaseInsensitiveContains("apple") },
        "Public live search returns Apple listings: \(provider)")
      let output = root.appendingPathComponent(".local/oracle/security-search-live-\(provider.lowercased()).json")
      let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      try encoder.encode(results).write(to: output, options: .atomic)
      print("Öffentliche Wertpapiersuche \(provider): \(results.count) Börsenplatz-Treffer für \(query).")
    }
  }
  return count
}

struct SecuritySearchCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.securitysearch"
  static func run() async throws -> Int { try await runSecuritySearchChecks() }
}
