import Foundation
import PortfolioCore
import ReferenceCases

struct QuoteCurrencyConversionCheckSuite: CheckSuite {
  static let module: CheckModule = .core
  static let name = "core.quotecurrency"
  static func run() async throws -> Int {
    var count = 0
    func expect(_ value: Bool, _ message: String) throws {
      try require(value, message)
      count += 1
    }
    let rates = [
      ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: "1.2"),
      ExchangeRate(date: "2025-01-06", baseCurrency: "EUR", currency: "USD", rate: "1.3"),
      ExchangeRate(date: "2025-01-03", baseCurrency: "EUR", currency: "CHF", rate: "0.9"),
      ExchangeRate(date: "2025-01-07", baseCurrency: "EUR", currency: "CHF", rate: "0.95"),
    ]
    struct Golden: Decodable {
      struct Row: Decodable { let pair: String; let date: String; let conversions: [String] }
      let cases: [Row]
    }
    let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf:
      ReferenceCase(id: "fx/cross-currency").file("oracle/cross-currency")))
    // PP's converter multiplies scaled integers and rounds HALF_DOWN. Applying
    // the same independent integer results at quote scale verifies all 8 digits.
    let units = [1, 2, 13, 50, 100, 10000, 100000000]
    for row in golden.cases {
      let pair = row.pair.split(separator: "-").map(String.init)
      let first = pair.contains("CHF") ? "2025-01-03" : "2025-01-02"
      guard row.date >= first else { continue }
      for (i, units) in units.enumerated() where Decimal(string: row.conversions[i])! > 0 {
        let source = Security(id: "s", name: "Index", currency: pair[0], prices: [
          Price(date: row.date, value: NSDecimalNumber(decimal: Decimal(units) / 100_000_000).stringValue)])
        let result = try convertingSecurityQuotes(source, to: pair[1], rates: rates)
        let expected = Decimal(string: row.conversions[i])! / 100_000_000
        try expect(Decimal(string: result.prices[0].value) == expected,
          "Original PP FX integer rounding at quote precision: \(row.pair) \(row.date) \(units)")
      }
    }
    let source = Security(id: "s", name: "Index", currency: "EUR",
      prices: [Price(date: "2025-01-05", value: "100")],
      latest: Price(date: "2025-01-06", value: "100"),
      latestDetails: .init(high: "110", low: "0", volume: "123"))
    let converted = try convertingSecurityQuotes(source, to: "USD", rates: rates)
    try expect(converted.prices[0].value == "120" && converted.latest?.value == "130"
      && converted.latestDetails == .init(high: "143", low: "0", volume: "123"),
      "Each quote uses its date; latest OHLC converts and volume is unchanged")
    do {
      _ = try convertingSecurityQuotes(source, to: "USD", rates: [])
      throw CheckFailure(description: "Missing FX was accepted")
    } catch QuoteCurrencyConversionError.missingRate { count += 1 }
    for bad in ["0", "-1", "NaN", "92233720368.54775808"] {
      var invalid = source
      invalid.prices[0].value = bad
      do {
        _ = try convertingSecurityQuotes(invalid, to: "USD", rates: rates)
        throw CheckFailure(description: "Invalid quote accepted: \(bad)")
      } catch QuoteCurrencyConversionError.invalidQuote { count += 1 }
    }
    var doc = PortfolioDocument(securities: [Security(id: "index", name: "Index", currency: "USD",
      prices: [Price(date: "2025-01-02", value: "120"), Price(date: "2025-01-06", value: "130")])],
      accounts: [Account(id: "cash", name: "Cash", currency: "EUR")], transactions: [
        Transaction(id: "deposit", ownerType: "account", ownerId: "cash", type: "DEPOSIT",
          date: "2025-01-02", amount: "100", currency: "EUR", shares: "0")], exchangeRates: rates)
    let euro = try calculateBenchmark(doc, securityId: "index", from: "2025-01-02", date: "2025-01-06")
    try expect(euro.currency == "EUR" && euro.changePercent == 0
      && euro.timeline.first?.value == 100 && euro.timeline.last?.value == 100,
      "USD index with changing FX has a flat EUR benchmark at independently known values")
    let usd = try calculateBenchmark(doc, securityId: "index", from: "2025-01-02", date: "2025-01-06", currency: "USD")
    try expect(abs((usd.changePercent ?? 0) - 8.3333333333333) < 1e-8,
      "USD report keeps native index return")
    doc.exchangeRates = nil
    let missing = try calculateBenchmark(doc, securityId: "index", from: "2025-01-02", date: "2025-01-06")
    try expect(missing.timeline.isEmpty && !missing.warnings.isEmpty,
      "Missing FX never produces a mislabeled EUR benchmark")
    return count
  }
}
