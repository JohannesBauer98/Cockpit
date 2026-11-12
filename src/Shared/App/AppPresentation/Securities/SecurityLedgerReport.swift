import AppContracts
import PortfolioCore

package func securityLedgerBookings(_ securityId: String, document: PortfolioDocument)
  -> [Transaction]
{
  let rows = document.transactions.filter { $0.securityId == securityId }
  let tradePairs = Set(
    rows.filter {
      $0.ownerType == "portfolio" && ["BUY", "SELL"].contains($0.type)
    }.compactMap(\.crossEntryId))
  return rows.filter { row in
    !(row.ownerType == "account" && ["BUY", "SELL"].contains(row.type)
      && row.crossEntryId.map(tradePairs.contains) == true)
  }
}

package struct SecurityLedgerPositions: Sendable {
  package let holdings: [Holding]
  package let reportCurrency: String

  package var showsHistoricalCost: Bool {
    holdings.contains { $0.currency != reportCurrency }
  }

  package func historicalCostText(_ holding: Holding) -> String {
    guard holding.currency != reportCurrency else { return "" }
    guard let amount = holding.costBasisInReportCurrency else {
      return L10n.text("Unknown", key: "report.unknown")
    }
    return WorkbenchFormat.money(amount, reportCurrency)
  }

  package init(holdings: [Holding], reportCurrency: String) {
    self.holdings = holdings
    self.reportCurrency = reportCurrency
  }
}

package func securityLedgerPositions(
  _ securityId: String, document: PortfolioDocument, date: String, costMethod: String
) throws -> SecurityLedgerPositions {
  let overview = try calculateOverview(
    document, options: OverviewOptions(date: date, from: date, costMethod: costMethod))
  return SecurityLedgerPositions(
    holdings: overview.holdings.filter { $0.securityId == securityId },
    reportCurrency: overview.baseCurrency)
}

package func lastPrice(_ security: Security) -> Price? {
  let lastHistorical = security.prices.max { $0.date < $1.date }
  if let latest = security.latest, latest.date >= (lastHistorical?.date ?? "") { return latest }
  return lastHistorical
}
