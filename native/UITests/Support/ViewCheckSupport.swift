@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

struct CheckFailure: Error, CustomStringConvertible {
  let description: String
}

@MainActor var count = 0
@MainActor func require(_ result: @autoclosure () -> Bool, _ message: String) throws {
  guard result() else { throw CheckFailure(description: message) }
  count += 1
}
func approximate(_ value: Double?, _ expected: Double) -> Bool {
  value.map { abs($0 - expected) < 0.000001 } ?? false
}
func value(_ result: DashboardReportResult) -> Double? {
  guard case .number(let number) = result.report else { return nil }
  return number.value
}

