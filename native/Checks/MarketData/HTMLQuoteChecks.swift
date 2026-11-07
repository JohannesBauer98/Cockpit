import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private struct HTMLQuoteCases: Decodable {
  struct Case: Decodable { var id: String; var body: String }
  var oracleDate: String
  var cases: [Case]
}
private struct HTMLQuoteGoldens: Decodable {
  struct Quote: Decodable {
    var date: String; var value: String; var high: String; var low: String; var volume: String
  }
  struct Case: Decodable { var id: String; var quotes: [Quote]; var errors: [String] }
  var cases: [Case]
}

func runHTMLQuoteChecks() async throws -> Int {
  let root = CheckPaths.repository
  let fixtures = try JSONDecoder().decode(HTMLQuoteCases.self,
    from: Data(contentsOf: ReferenceCase(id: "market/html-table-fixtures").file("metadata/html-table-fixtures.json")))
  let oracle = try JSONDecoder().decode(HTMLQuoteGoldens.self,
    from: Data(contentsOf: ReferenceCase(id: "market/html-table-fixtures").file("oracle/html-table-fixtures")))
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.calendar = Calendar(identifier: .gregorian)
  formatter.timeZone = .current
  formatter.dateFormat = "yyyy-MM-dd HH:mm"
  let now = formatter.date(from: fixtures.oracleDate + " 12:00")!
  var count = 0
  func check(_ value: Bool, _ message: String) throws { try require(value, message); count += 1 }
  func quote(_ raw: String) throws -> String? {
    if raw == "-1" { return nil }
    guard let number = Decimal(string: raw) else { throw CheckFailure(description: "Bad HTML golden value") }
    return NSDecimalNumber(decimal: number / 100_000_000).stringValue
  }
  for item in fixtures.cases {
    let original = oracle.cases.first { $0.id == item.id }!
    if original.quotes.isEmpty {
      var rejected = false
      do { _ = try parseHTMLQuotes(Data(item.body.utf8), now: now) } catch { rejected = true }
      try check(rejected, "First recognized HTML table cannot fall through to different data: \(item.id)")
      continue
    }
    let result = try parseHTMLQuotes(Data(item.body.utf8), now: now)
    let qualified = item.id == "german-smart-invalid-date"
    let expected = original.quotes.filter { !qualified || $0.date != "2025-02-28" }.sorted { $0.date < $1.date }
    let prices = try expected.map { Price(date: $0.date, value: try quote($0.value)!) }
    try check(result.prices == prices, "Original HTML date/number/header/time/order fields: \(item.id)")
    let latest = expected.last!
    try check(result.latestQuote?.price == prices.last
      && result.latestQuote?.details.high == quote(latest.high)
      && result.latestQuote?.details.low == quote(latest.low)
      && result.latestQuote?.details.volume == (latest.volume == "-1" ? nil : latest.volume),
      "HTML latest high/low/volume retains original zero versus unknown: \(item.id)")
    if !original.errors.isEmpty || qualified {
      try check(!result.warnings.isEmpty, "Invalid HTML rows are visible; calendar dates are never silently clamped")
    }
  }
  let simple = "<html><table><tr><th>Date</th><th>Close</th></tr><tr><td>2025-01-02</td><td>12.34</td></tr></table></html>"
  var rejected = false
  do {
    _ = try parseHTMLQuotes(Data(simple.replacingOccurrences(of: "<th>Date</th>",
      with: "<th colspan='999999999'>Date</th>").utf8), now: now)
  } catch { rejected = true }
  try check(rejected, "HTML colspan expansion is bounded before allocation")
  let task = Task {
    withUnsafeCurrentTask { $0?.cancel() }
    return try parseHTMLQuotes(Data(simple.utf8), now: now)
  }
  rejected = false
  do { _ = try await task.value } catch { rejected = error is CancellationError }
  try check(rejected, "Cancelled HTML extraction yields no price result")
  let customTask = Task {
    withUnsafeCurrentTask { $0?.cancel() }
    return try parseHTMLQuotes(Data(simple.utf8), dateColumn: 0, priceColumn: 1, now: now)
  }
  rejected = false
  do { _ = try await customTask.value } catch { rejected = error is CancellationError }
  try check(rejected, "Cancelled custom-column extraction cannot bypass shared cancellation")
  let manyRows = "<html><table>" + String(repeating: "<tr><td>x</td></tr>", count: 200_001) + "</table></html>"
  rejected = false
  do { _ = try parseHTMLQuotes(Data(manyRows.utf8), dateColumn: 0, priceColumn: 1, now: now) }
  catch { rejected = true }
  try check(rejected, "Global HTML row bound also applies before custom-column extraction")
  let timeTable = "<table><tr><th>Zeit</th><th>Kurs</th></tr><tr><td>17:30</td><td>12</td></tr></table>"
  let shifted = formatter.date(from: "2030-01-02 12:00")!
  try check(try parseHTMLQuotes(Data(timeTable.utf8), now: shifted).prices.first?.date == "2030-01-02",
    "Time-only tables use supplied local date, not an implicit test-run date")
  return count
}

struct HTMLQuoteCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.htmlquote"
  static func run() async throws -> Int { try await runHTMLQuoteChecks() }
}
