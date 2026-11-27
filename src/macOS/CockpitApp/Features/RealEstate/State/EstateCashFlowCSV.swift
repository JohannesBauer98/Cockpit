import AppContracts
import Foundation
import PortfolioCore

package func estateCashFlowCSV(_ years: [String: RealEstateCashTotals?], currency: String) -> String {
  let headers = ["Year", "Currency", "Income", "Operating costs", "Interest", "Principal", "Loan drawdowns",
    "Reserve movements", "Operating cash flow", "Cash flow after reserves"]
  let lines = years.keys.sorted().map { year -> [String] in
    let value = years[year] ?? nil
    let amounts = [value?.income, value.map { -$0.expenses }, value.map { -$0.interest },
      value.map { -$0.principal }, value?.drawdowns, value?.reserveMovements, value?.net,
      value.map { $0.net + $0.reserveMovements }]
    return [year, currency] + amounts.map { $0.map { NSDecimalNumber(decimal: $0).stringValue } ?? "" }
  }
  return ([headers.map { L10n.text($0) }] + lines).map { row in
    row.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",")
  }.joined(separator: "\r\n") + "\r\n"
}
