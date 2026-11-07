import ReferenceCases
import Foundation
import PortfolioMarketData

func runJSONFilterChecks() throws -> Int {
  struct Price: Decodable {
    var date: String
    var scaled: String
  }
  struct ProviderCase: Decodable {
    var datePath: String
    var closePath: String
    var prices: [Price]
  }
  struct Provider: Decodable {
    var body: String
    var cases: [ProviderCase]
  }
  let provider = try JSONDecoder().decode(
    Provider.self,
    from: Data(contentsOf: ReferenceCase(id: "market/json-filter-provider").file("oracle/json-filter-provider")))
  var count = 0
  for row in provider.cases {
    let result = try parseJSONQuotes(
      Data(provider.body.utf8),
      properties: ["GENERIC-JSON-DATE": row.datePath, "GENERIC-JSON-CLOSE": row.closePath],
      allowEmpty: true)
    let expected = row.prices.map {
      ($0.date, NSDecimalNumber(decimal: Decimal(string: $0.scaled)! / 100_000_000).stringValue)
    }
    try require(
      result.prices.map(\.date) == expected.map(\.0)
        && result.prices.map(\.value) == expected.map(\.1),
      "original GenericJSON provider filter \(row.datePath)")
    count += 1
  }
  struct EngineCase: Decodable {
    var path: String
    var result: [String]?
  }
  struct Engine: Decodable {
    var body: String
    var cases: [EngineCase]
  }
  let engine = try JSONDecoder().decode(
    Engine.self,
    from: Data(contentsOf: ReferenceCase(id: "market/json-filter-engine").file("oracle/json-filter-engine")))
  var body = try JSONSerialization.jsonObject(with: Data(engine.body.utf8)) as! [String: Any]
  var rows = body["rows"] as! [[String: Any]]
  var idToDay: [String: String] = [:]
  for index in rows.indices {
    let day = String(format: "2025-01-%02d", index + 1)
    idToDay[rows[index]["id"] as! String] = day
    rows[index]["date"] = day
    rows[index]["close"] = index + 1
  }
  body["rows"] = rows
  let bodyData = try JSONSerialization.data(withJSONObject: body)
  for row in engine.cases {
    guard let ids = row.result,
      !row.path.contains("===") && !row.path.contains("!==") && !row.path.contains(" =~ ")
        && !row.path.contains(" in ") && !row.path.contains("\\t") && !row.path.contains("\\u")
    else { continue }
    let prefix = String(row.path.dropLast(3))
    let result = try parseJSONQuotes(
      bodyData,
      properties: ["GENERIC-JSON-DATE": prefix + ".date", "GENERIC-JSON-CLOSE": prefix + ".close"],
      allowEmpty: true)
    try require(
      result.prices.map(\.date) == ids.compactMap { idToDay[$0] }.sorted(),
      "original JsonPath filter selection \(row.path)")
    count += 1
  }
  for row in engine.cases
  where row.result == nil || row.path.contains("===") || row.path.contains("!==")
    || row.path.contains(" =~ ") || row.path.contains(" in ") || row.path.contains("\\t")
    || row.path.contains("\\u")
  {
    let prefix = String(row.path.dropLast(3))
    var rejected = false
    do {
      _ = try parseJSONQuotes(
        bodyData,
        properties: [
          "GENERIC-JSON-DATE": prefix + ".date", "GENERIC-JSON-CLOSE": prefix + ".close",
        ], allowEmpty: true)
    } catch { rejected = true }
    try require(rejected, "unsupported original expression is rejected: \(row.path)")
    count += 1
  }
  let edge = try JSONDecoder().decode(
    Engine.self,
    from: Data(contentsOf: ReferenceCase(id: "market/json-filter-edges").file("oracle/json-filter-edges")))
  for row in edge.cases {
    let prefix = row.path.hasSuffix(".id") ? String(row.path.dropLast(3)) : row.path
    var rejected = false
    do {
      _ = try parseJSONQuotes(
        Data(edge.body.utf8),
        properties: [
          "GENERIC-JSON-DATE": prefix + ".date", "GENERIC-JSON-CLOSE": prefix + ".close",
        ], allowEmpty: true)
    } catch { rejected = true }
    try require(rejected, "original precision/Unicode edge rejected before selection: \(row.path)")
    count += 1
  }
  let rejects = [
    ("[{\"date\":\"2025-01-01\",\"close\":9007199254740993}]", "$[?(@.close == 1)]"),
    ("[{\"date\":\"2025-01-01\",\"close\":0.12345678901234567890123456789}]", "$[?(@.close == 1)]"),
    ("[{\"date\":\"2025-01-01\",\"close\":1e3}]", "$[?(@.close == 1)]"),
    ("[{\"date\":\"2025-01-01\",\"close\":1}]", "$[?(@.close === 1)]"),
    ("[{\"date\":\"2025-01-01\",\"close\":1}]", "$[?(@.close =~ /1/)]"),
  ]
  for (body, prefix) in rejects {
    var rejected = false
    do {
      _ = try parseJSONQuotes(
        Data(body.utf8),
        properties: [
          "GENERIC-JSON-DATE": prefix + ".date", "GENERIC-JSON-CLOSE": prefix + ".close",
        ])
    } catch { rejected = true }
    try require(rejected, "unsafe/unsupported filter rejects before selecting prices")
    count += 1
  }
  let smallBody = "[{\"date\":\"2025-01-01\",\"close\":1}]"
  let prefix = "$[?(@.close == 1)]"
  for raw in [
    "0." + String(repeating: "0", count: 150) + "1", "0." + String(repeating: "0", count: 150),
  ] {
    let body = "[{\"date\":\"2025-01-01\",\"close\":1,\"x\":\(raw)}]"
    var rejected = false
    do {
      _ = try parseJSONQuotes(
        Data(body.utf8),
        properties: [
          "GENERIC-JSON-DATE": prefix + ".date", "GENERIC-JSON-CLOSE": prefix + ".close",
        ])
    } catch { rejected = true }
    try require(rejected, "tiny numeric token is rejected before lossy selection")
    count += 1
  }
  let deep = String(repeating: "(", count: 17) + "@.close == 1" + String(repeating: ")", count: 17)
  let longExpression = String(repeating: "@.close == 1 || ", count: 40) + "@.close == 1"
  for expression in [deep, longExpression, "@.close == 'a\tb'"] {
    let path = "$[?(" + expression + ")]"
    var rejected = false
    do {
      _ = try parseJSONQuotes(
        Data(smallBody.utf8),
        properties: ["GENERIC-JSON-DATE": path + ".date", "GENERIC-JSON-CLOSE": path + ".close"])
    } catch { rejected = true }
    try require(rejected, "deep, complex or raw-control predicate is rejected")
    count += 1
  }
  let control = "[{\"date\":\"2025-01-01\",\"close\":1,\"name\":\"a\\tb\"}]"
  let controlResult = try parseJSONQuotes(
    Data(control.utf8),
    properties: ["GENERIC-JSON-DATE": prefix + ".date", "GENERIC-JSON-CLOSE": prefix + ".close"])
  try require(
    controlResult.prices.first?.value == "1",
    "escaped data control character does not prevent safe selection")
  count += 1
  let terms = Array(repeating: "@.close == 2", count: 30).joined(separator: " || ")
  let budgetPath = "$[?(" + terms + ")]"
  let oneRow = "{\"date\":\"2025-01-01\",\"close\":1}"
  let manyRows = "[" + Array(repeating: oneRow, count: 34_000).joined(separator: ",") + "]"
  var budgetRejected = false
  do {
    _ = try parseJSONQuotes(
      Data(manyRows.utf8),
      properties: [
        "GENERIC-JSON-DATE": budgetPath + ".date", "GENERIC-JSON-CLOSE": budgetPath + ".close",
      ], allowEmpty: true)
  } catch { budgetRejected = error.localizedDescription.contains("Filteroperationen") }
  try require(budgetRejected, "filter evaluation stops at the operation budget")
  count += 1
  return count
}

func runJSONFilterCancellationChecks() async throws -> Int {
  let task = Task {
    withUnsafeCurrentTask { $0?.cancel() }
    return try parseJSONQuotes(
      Data("[{\"date\":\"2025-01-01\",\"close\":1}]".utf8),
      properties: [
        "GENERIC-JSON-DATE": "$[?(@.close == 1)].date",
        "GENERIC-JSON-CLOSE": "$[?(@.close == 1)].close",
      ])
  }
  var cancelled = false
  do { _ = try await task.value } catch is CancellationError { cancelled = true }
  try require(cancelled, "cancelled filter selection stops before yielding prices")
  return 1
}

struct JSONFilterCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.jsonfilter"
  static func run() async throws -> Int { try runJSONFilterChecks() }
}

struct JSONFilterCancellationCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.jsonfiltercancellation"
  static func run() async throws -> Int { try await runJSONFilterCancellationChecks() }
}
