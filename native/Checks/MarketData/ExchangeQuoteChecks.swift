import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

func runExchangeQuoteChecks() throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  let root = CheckPaths.repository
  let fixtures =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: ReferenceCase(id: "market/exchange-quote-fixtures").file("metadata/exchange-quote-fixtures.json")))
    as! [String: Any]
  let oracle =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/exchange-quote-fixtures").file("oracle/exchange-quote-fixtures"))
    ) as! [String: Any]
  for (fixture, expectedCase) in zip(
    fixtures["cases"] as! [[String: Any]], oracle["cases"] as! [[String: Any]])
  {
    let provider = fixture["provider"] as! String
    let rows =
      try JSONSerialization.jsonObject(with: Data((fixture["body"] as! String).utf8)) as! [[Any]]
    let expected = expectedCase["quotes"] as! [[String: Any]]
    func parse(_ value: Any) throws -> QuoteResult {
      let data = try JSONSerialization.data(withJSONObject: value)
      return try provider == "BITFINEX" ? parseBitfinexQuotes(data) : parseMEXCQuotes(data)
    }
    for (row, golden) in zip(rows, expected) {
      let result = try parse(row).latestQuote!
      func scaled(_ value: String?) -> String {
        guard let value else { return "-1" }
        return NSDecimalNumber(decimal: Decimal(string: value)! * 100_000_000).stringValue
      }
      try check(
        result.price.date == golden["date"] as? String
          && scaled(result.price.value) == golden["value"] as? String
          && scaled(result.details.high) == golden["high"] as? String
          && scaled(result.details.low) == golden["low"] as? String
          && (result.details.volume ?? "-1") == golden["volume"] as? String,
        "\(provider) original UTC/close/high/low/legacy volume")
    }
    let series = try parse(rows.reversed().map { $0 })
    try check(
      series.prices.count == rows.count && series.prices.first?.date == "2025-01-02"
        && series.latestQuote?.price == series.prices.last,
      "\(provider) sorts historical quotes and retains newest OHLC")
    try check(try parse([] as [Any]).prices.isEmpty, "\(provider) empty response remains empty")
    for malformed: Any in [
      [NSNull(), 1, 2, 3, 4, 5], [1e100, 1, 2, 3, 4, 5], [1_735_776_000_000, 1],
      [1_735_776_000_000, 1, "broken", 3, 4, 5],
    ] {
      var rejected = false
      do { _ = try parse(malformed) } catch { rejected = true }
      try check(rejected, "\(provider) malformed timestamp/row fails without partial data")
    }
  }
  return count
}

struct ExchangeQuoteCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.exchangequote"
  static func run() async throws -> Int { try runExchangeQuoteChecks() }
}
