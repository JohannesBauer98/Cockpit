import ReferenceCases
import Foundation
import PortfolioMarketData

func runJSONUnicodeChecks() throws -> Int {
  struct OriginalPrice: Decodable {
    var date: String
    var scaled: String
  }
  struct Case: Decodable {
    var id: String
    var body: String
    var datePath: String
    var closePath: String
    var prices: [OriginalPrice]
    var errors: [String]
  }
  struct Golden: Decodable { var cases: [Case] }
  let golden = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: ReferenceCase(id: "market/json-unicode").file("oracle/json-unicode")))
  var count = 0
  for row in golden.cases {
    let props = ["GENERIC-JSON-DATE": row.datePath, "GENERIC-JSON-CLOSE": row.closePath]
    if row.id.hasPrefix("collision:") || row.id == "same-exact-key-last-wins" || !row.errors.isEmpty
    {
      var rejected = false
      do { _ = try parseJSONQuotes(Data(row.body.utf8), properties: props, allowEmpty: true) } catch
      { rejected = true }
      try require(
        rejected,
        "canonical-colliding JSON keys rejected before Foundation dictionary conversion: \(row.id)")
    } else {
      let result = try parseJSONQuotes(Data(row.body.utf8), properties: props, allowEmpty: true)
      let expected = row.prices.map {
        ($0.date, NSDecimalNumber(decimal: Decimal(string: $0.scaled)! / 100_000_000).stringValue)
      }
      try require(
        result.prices.map(\.date) == expected.map(\.0)
          && result.prices.map(\.value) == expected.map(\.1),
        "original GenericJSON Unicode selection \(row.id)")
    }
    count += 1
  }
  let encodedKey = "[{\"date\":\"2025-01-01\",\"close\":1,\"é\":7,\"e\\u0301\":8}]"
  var rejected = false
  do {
    _ = try parseJSONQuotes(
      Data(encodedKey.utf8),
      properties: [
        "GENERIC-JSON-DATE": "$[?(@['é'] == 7)].date",
        "GENERIC-JSON-CLOSE": "$[?(@['é'] == 7)].close",
      ])
  } catch { rejected = true }
  try require(rejected, "canonical collision through escaped key is rejected")
  count += 1
  let deep = String(repeating: "[", count: 130) + "0" + String(repeating: "]", count: 130)
  rejected = false
  do {
    _ = try parseJSONQuotes(
      Data(deep.utf8),
      properties: [
        "GENERIC-JSON-DATE": "$[?(@.x == 1)].date", "GENERIC-JSON-CLOSE": "$[?(@.x == 1)].close",
      ])
  } catch { rejected = true }
  try require(rejected, "unicode key preflight has bounded depth")
  count += 1
  return count
}

struct JSONUnicodeCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.jsonunicode"
  static func run() async throws -> Int { try runJSONUnicodeChecks() }
}
