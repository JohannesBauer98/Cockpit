import ReferenceCases
import Foundation
import PortfolioCore

func runCrossCurrencyChecks() throws -> Int {
  struct Golden: Decodable {
    struct Case: Decodable {
      var pair: String
      var date: String
      var rate: String
      var conversions: [String]
    }
    var cases: [Case]
  }
  let golden = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: ReferenceCase(id: "fx/cross-currency").file("oracle/cross-currency")))
  let document = PortfolioDocument(exchangeRates: [
    ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: "1.2"),
    ExchangeRate(date: "2025-01-06", baseCurrency: "EUR", currency: "USD", rate: "1.3"),
    ExchangeRate(date: "2025-01-03", baseCurrency: "EUR", currency: "CHF", rate: "0.9"),
    ExchangeRate(date: "2025-01-07", baseCurrency: "EUR", currency: "CHF", rate: "0.95"),
  ])
  let fx = try PortfolioFX(document)
  let amounts = [1, 2, 13, 50, 100, 10000, 100000000, -1, -2, -13, -50, -100]
  var count = 0
  for sample in golden.cases {
    let currencies = sample.pair.split(separator: "-").map(String.init)
    let firstAvailable = (currencies.contains("CHF") ? "2025-01-03" : "2025-01-02")
    let actualRate = try fx.rate(from: currencies[0], to: currencies[1], date: sample.date)
    if sample.date < firstAvailable {
      // Native explicitly reports absent historical data rather than selecting a future quote.
      try require(actualRate == nil, "Missing earlier FX: \(sample.pair) \(sample.date)")
      count += 1
      continue
    }
    let expected = Decimal(string: sample.rate, locale: Locale(identifier: "en_US_POSIX"))!
    try require(actualRate.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) } == expected,
      "PP cross rate \(sample.pair) \(sample.date)")
    count += 1
    for (index, amount) in amounts.enumerated() {
      let input = NSDecimalNumber(decimal: Decimal(amount) / 100).stringValue
      let expectedCents = Decimal(string: sample.conversions[index])!
      let converted = try fx.convert(input, from: currencies[0], to: currencies[1], date: sample.date)
      let value = converted.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
      try require(value == expectedCents / 100, "PP FX money \(sample.pair) \(sample.date) \(amount)")
      count += 1
    }
  }
  return count
}

struct CrossCurrencyCheckSuite: CheckSuite {
  static let module: CheckModule = .core
  static let name = "core.crosscurrency"
  static func run() async throws -> Int { try runCrossCurrencyChecks() }
}
