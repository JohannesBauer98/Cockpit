import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore

package func reportIncomeBookings(_ context: PortfolioReportContext) -> [Transaction] {
  let options = context.options
  return context.document.transactions.filter { row in
    let date = String(row.date.prefix(10))
    return row.ownerType == "account" && contains(row, in: context)
      && ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"].contains(row.type)
      && date <= options.date && options.from.map { date > $0 } != false
  }
}
