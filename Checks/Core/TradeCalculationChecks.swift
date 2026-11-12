import Foundation
import PortfolioCore
import ReferenceCases

func runTradeCalculationChecks() throws -> Int {
  var count = 0
  func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    try require(condition(), message)
    count += 1
  }
  struct Oracle: Decodable {
    struct Case: Decodable {
      let type, shares, quote, fees, taxes, exchangeRate: String
      let grossCents, convertedGrossCents, totalCents: String
    }
    let cases: [Case]
  }
  let oracle = try JSONDecoder().decode(
    Oracle.self,
    from: Data(contentsOf: ReferenceCase(id: "bookings/trade-dialog").file("oracle/settlements")))
  func cents(_ value: String) -> String {
    NSDecimalNumber(decimal: Decimal(string: value)! * 100).stringValue
  }
  for row in oracle.cases {
    let result = try TradeCalculation(
      type: row.type, shares: row.shares, quote: row.quote,
      fees: row.fees, taxes: row.taxes, exchangeRate: row.exchangeRate)
    try expect(
      cents(result.gross) == row.grossCents
        && cents(result.convertedGross) == row.convertedGrossCents
        && cents(result.total) == row.totalCents,
      "The original PP dialog's purchase, sale, FX and binary rounding results match")
  }
  return count
}
struct TradeCalculationChecks: CheckSuite {
  static let name = "core.trade-calculation"
  static let module: CheckModule = .core
  static func run() throws -> Int { try runTradeCalculationChecks() }
}
