import ReferenceCases
import Foundation
import PortfolioMarketData

func runJSONValueChecks() throws -> Int {
  struct OriginalPrice: Decodable {
    var date: String
    var scaled: String
    var high: String
    var low: String
    var volume: String
  }
  struct Case: Decodable {
    var id: String
    var body: String
    var factor: String?
    var aux: Bool
    var prices: [OriginalPrice]?
    var exception: String?
  }
  struct Golden: Decodable { var cases: [Case] }
  let golden = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: ReferenceCase(id: "market/json-values").file("oracle/json-values")))
  var checks = 0
  for c in golden.cases {
    var props = ["GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close"]
    if let factor = c.factor { props["GENERIC-JSON-FACTOR"] = factor }
    if c.aux {
      props["GENERIC-JSON-HIGH"] = "$[*].high"
      props["GENERIC-JSON-LOW"] = "$[*].low"
      props["GENERIC-JSON-VOLUME"] = "$[*].volume"
    }
    func significantCount(_ id: String) -> Int {
      let raw = id.replacingOccurrences(of: "date-precision-", with: "").replacingOccurrences(
        of: "precision-", with: "")
      return raw.filter(\.isNumber).drop(while: { $0 == "0" }).count
    }
    let rawPrecision = c.id.replacingOccurrences(of: "date-precision-", with: "")
      .replacingOccurrences(of: "precision-", with: "")
    let fractionalDigits =
      rawPrecision.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count
      ?? 0
    let unsafeNumeric =
      (c.id.hasPrefix("precision-") || c.id.hasPrefix("date-precision-"))
      && (significantCount(c.id) > 15 || fractionalDigits > 15)
    let deliberatelyRejected =
      unsafeNumeric || c.id == "aux-negative" || c.id == "string-999999999999999999999999999999"
    var native: QuoteResult?
    var parserFailed = false
    do {
      native = try parseJSONQuotes(Data(c.body.utf8), properties: props, allowEmpty: true)
    } catch { parserFailed = true }
    let original = c.prices ?? []
    if deliberatelyRejected {
      try require(parserFailed, "unsafe JSON case must throw before selection \(c.id)")
    } else if c.exception != nil || original.isEmpty {
      try require(
        parserFailed || native?.prices.isEmpty == true,
        "original empty/error must not accept a price \(c.id)")
    } else {
      try require(
        !parserFailed && native?.prices.count == original.count,
        "original JSON provider result count \(c.id)")
      for (result, expected) in zip(native!.prices, original) {
        let originalValue = NSDecimalNumber(
          decimal: Decimal(string: expected.scaled)! / 100_000_000
        ).stringValue
        try require(
          result.date == expected.date && result.value == originalValue,
          "original JSON provider price/date \(c.id)")
      }
      if c.aux, let expected = original.last, let latest = native!.latestQuote {
        func value(_ raw: String) -> String? {
          raw == "-1"
            ? nil : NSDecimalNumber(decimal: Decimal(string: raw)! / 100_000_000).stringValue
        }
        try require(
          latest.details.high == value(expected.high) && latest.details.low == value(expected.low)
            && latest.details.volume == (expected.volume == "-1" ? nil : expected.volume),
          "original JSON provider metadata \(c.id)")
      }
      if ["string-1e3", "string-1E+3", "string-1,234.56"].contains(c.id) {
        try require(
          native!.warnings.contains { $0.contains("Zahlenpräfix") },
          "partial numeric prefix is visible \(c.id)")
      }
    }
    checks += 1
  }
  for body in [
    "[{\"date\":\"2025-01-01\",\"close\":0.0000000049999999999999999999999999999999999}]",
    "[{\"date\":\"2025-01-01\",\"close\":999999999999999999999999999999999999999999}]",
  ] {
    var rejected = false
    do {
      _ = try parseJSONQuotes(
        Data(body.utf8),
        properties: ["GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close"])
    } catch { rejected = true }
    try require(rejected, "unrepresentable raw numeric token is rejected before JSONSerialization")
    checks += 1
  }
  let highPrecision = "[{\"date\":\"2025-01-01\",\"close\":\"0.1234567890123456789012345678\"}]"
  var rejectedProduct = false
  do {
    _ = try parseJSONQuotes(
      Data(highPrecision.utf8),
      properties: [
        "GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close",
        "GENERIC-JSON-FACTOR": "0.3333333333333333333333333333",
      ])
  } catch { rejectedProduct = true }
  try require(rejectedProduct, "combined close/factor precision is rejected before multiplication")
  checks += 1
  return checks
}

struct JSONValueCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.jsonvalue"
  static func run() async throws -> Int { try runJSONValueChecks() }
}
