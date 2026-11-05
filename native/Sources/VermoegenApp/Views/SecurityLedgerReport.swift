import PortfolioCore

func securityLedgerBookings(_ securityId: String, document: PortfolioDocument) -> [Transaction] {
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

func securityLedgerHoldings(
  _ securityId: String, document: PortfolioDocument, date: String, costMethod: String
) throws -> [Holding] {
  let overview = try calculateOverview(
    document, options: OverviewOptions(date: date, from: date, costMethod: costMethod))
  return overview.holdings.filter { $0.securityId == securityId }
}
