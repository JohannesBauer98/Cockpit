import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private struct JSONArrayCases: Decodable {
  struct Case: Decodable {
    var id: String; var body: String; var datePath: String; var closePath: String
    var highPath: String; var lowPath: String; var volumePath: String
    var properties: [String: String] {
      ["GENERIC-JSON-DATE": datePath, "GENERIC-JSON-CLOSE": closePath,
        "GENERIC-JSON-HIGH": highPath, "GENERIC-JSON-LOW": lowPath,
        "GENERIC-JSON-VOLUME": volumePath]
    }
  }
  var cases: [Case]
}
private struct JSONArrayGoldens: Decodable {
  struct Quote: Decodable {
    var date: String; var value: String; var high: String; var low: String; var volume: String
  }
  struct Case: Decodable { var id: String; var quotes: [Quote]; var errors: [String] }
  var cases: [Case]
}

func runJSONArraySelectorChecks() async throws -> Int {
  func originalQuote(_ value: String) throws -> String {
    guard let parsed = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) else {
      throw CheckFailure(description: "Malformed scaled original quote")
    }
    return NSDecimalNumber(decimal: parsed / 100_000_000).stringValue
  }
  let root = CheckPaths.repository
  let cases = try JSONDecoder().decode(JSONArrayCases.self,
    from: Data(contentsOf: ReferenceCase(id: "market/json-array-selectors").file("metadata/json-array-selectors.json")))
  let oracle = try JSONDecoder().decode(JSONArrayGoldens.self,
    from: Data(contentsOf: ReferenceCase(id: "market/json-array-selectors").file("oracle/json-array-selectors")))
  var count = 0
  func check(_ condition: Bool, _ label: String) throws { try require(condition, label); count += 1 }
  for item in cases.cases {
    let original = oracle.cases.first { $0.id == item.id }!
    // Original silently ignores the third slice component. Native rejects a step
    // explicitly instead of silently treating requested sampling as a full interval.
    let unsupportedStep = item.datePath.contains("[1:4:2]")
    if !original.errors.isEmpty || original.quotes.isEmpty || unsupportedStep {
      var rejected = false
      do { _ = try parseJSONQuotes(Data(item.body.utf8), properties: item.properties) }
      catch { rejected = true }
      try check(rejected, "Original invalid/empty selector or explicit unsupported step rejects: \(item.id)")
      continue
    }
    let actual = try parseJSONQuotes(Data(item.body.utf8), properties: item.properties)
    var merged: [String: JSONArrayGoldens.Quote] = [:]
    for quote in original.quotes where merged[quote.date] == nil { merged[quote.date] = quote }
    let expected = try merged.values.sorted { $0.date < $1.date }.map {
      Price(date: $0.date, value: try originalQuote($0.value))
    }
    try check(actual.prices == expected,
      "Original JSON slice/union values after chronological per-date merge: \(item.id)")
    let last = merged[expected.last!.date]!
    try check(actual.latestQuote?.price == expected.last
      && actual.latestQuote?.details.high == originalQuote(last.high)
      && actual.latestQuote?.details.low == originalQuote(last.low)
      && actual.latestQuote?.details.volume == last.volume,
      "JSON array selectors keep original latest high/low/volume aligned: \(item.id)")
  }
  let body = Data(#"{"rows":[{"date":"2025-01-01","close":10},{"date":"2025-01-02","close":20}]}"#.utf8)
  let defaults = ["GENERIC-JSON-DATE": "$.rows[*].date", "GENERIC-JSON-CLOSE": "$.rows[*].close"]
  for path in ["$.rows[:].date", "$.rows[0:2:1].date", "$.rows[0,,1].date", "$.rows[?(@.close === 10)].date", "$..date"] {
    var rejected = false
    do { _ = try parseJSONQuotes(body, properties: defaults.merging(["GENERIC-JSON-DATE": path]) { _, new in new }) }
    catch { rejected = true }
    try check(rejected, "Unsupported JSON operation never changes prices")
  }
  var rejected = false
  do { _ = try parseJSONQuotes(body, properties: ["GENERIC-JSON-DATE":"$.rows[0,1].date", "GENERIC-JSON-CLOSE":"$.rows[0].close"]) }
  catch { rejected = error.localizedDescription.contains("unterschiedliche Längen") }
  try check(rejected, "Union selection cannot shift mismatched date/close rows")
  rejected = false
  do { _ = try parseJSONQuotes(body, properties: defaults.merging(["GENERIC-JSON-DATE": "$" + String(repeating: ".*", count: 65)]) { _, new in new }) }
  catch { rejected = error.localizedDescription.contains("tief") }
  try check(rejected, "Dot wildcard cannot bypass JSON path depth bound")
  let huge = try JSONSerialization.data(withJSONObject: ["rows": Array(repeating: ["date":"2025-01-01","close":"1"], count: 100_001)])
  rejected = false
  do { _ = try parseJSONQuotes(huge, properties: ["GENERIC-JSON-DATE":"$.rows[-2147483648:2147483647].date", "GENERIC-JSON-CLOSE":"$.rows[-2147483648:2147483647].close"]) }
  catch { rejected = error.localizedDescription.contains("Zu viele") }
  try check(rejected, "Extreme signed slice bounds use bounded work and stop oversized results")
  let extreme = try parseJSONQuotes(body, properties: ["GENERIC-JSON-DATE":"$.rows[-2147483648:2147483647].date", "GENERIC-JSON-CLOSE":"$.rows[-2147483648:2147483647].close"])
  try check(extreme.prices.map(\.value) == ["10", "20"],
    "Extreme bounds skip only out-of-range indices and preserve merged prices")
  let task = Task {
    withUnsafeCurrentTask { $0?.cancel() }
    return try parseJSONQuotes(body, properties: defaults)
  }
  rejected = false
  do { _ = try await task.value } catch { rejected = error is CancellationError }
  try check(rejected, "Cancelled JSON selection returns no quote result")
  return count
}

struct JSONArraySelectorCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.jsonarrayselector"
  static func run() async throws -> Int { try await runJSONArraySelectorChecks() }
}
