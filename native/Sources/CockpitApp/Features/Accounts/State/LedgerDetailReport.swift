import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore

package struct LedgerBalancesReport: Sendable {
  package let cashValue: String?
  package let accountBalances: [String: String]
  package let portfolioValues: [String: String]
  package let portfolioTotal: String?

  package init(
    cashValue: String? = nil, accountBalances: [String: String], portfolioValues: [String: String],
    portfolioTotal: String? = nil
  ) {
    self.cashValue = cashValue
    self.accountBalances = accountBalances
    self.portfolioValues = portfolioValues
    self.portfolioTotal = portfolioTotal
  }
}

package func calculateLedgerBalances(
  document: PortfolioDocument, date: String
) throws -> LedgerBalancesReport {
  // The list uses the whole document and needs only the end-of-day valuation.
  let snapshot = try calculateOverview(document, options: OverviewOptions(date: date, from: date))
  try Task.checkCancellation()
  let fx = try PortfolioFX(document)
  let holdings = Dictionary(grouping: snapshot.holdings, by: \.portfolioId)
  func marketValue(of positions: [Holding]) throws -> Decimal? {
    var total: Decimal = 0
    for holding in positions {
      guard let value = holding.value,
        let converted = try fx.convert(
          value, from: holding.currency, to: snapshot.baseCurrency, date: date),
        let amount = WorkbenchFormat.decimal(converted)
      else { return nil }
      total += amount
    }
    return total
  }
  var values: [String: String] = [:]
  var total: Decimal = 0
  for portfolio in document.portfolios {
    try Task.checkCancellation()
    if let value = try marketValue(of: holdings[portfolio.id] ?? []) {
      values[portfolio.id] = NSDecimalNumber(decimal: value).stringValue
      total += value
    }
  }
  return LedgerBalancesReport(
    cashValue: snapshot.cashValue,
    accountBalances: Dictionary(
      uniqueKeysWithValues: snapshot.balances.map { ($0.accountId, $0.balance) }),
    portfolioValues: values,
    portfolioTotal: values.count == document.portfolios.count
      ? NSDecimalNumber(decimal: total).stringValue : nil)
}

package struct LedgerDetailReport: Sendable {
  package let overview: Overview
  package var positions: [LedgerReportPosition] = []
  package var referenceBalance: AccountBalance? = nil
  package var referenceWarnings: [String] = []

  package init(
    overview: Overview, positions: [LedgerReportPosition] = [],
    referenceBalance: AccountBalance? = nil, referenceWarnings: [String] = []
  ) {
    self.overview = overview
    self.positions = positions
    self.referenceBalance = referenceBalance
    self.referenceWarnings = referenceWarnings
  }
}

package struct LedgerReportPosition: Identifiable, Sendable {
  package let holding: Holding
  package let metrics: HoldingReportMetrics
  package var id: String { holding.securityId }

  package var gainPercentText: String {
    let digits = metrics.gainPercent.map { $0 != 0 && abs($0) < 0.01 } == true ? 2...10 : 2...2
    return WorkbenchFormat.percent(metrics.gainPercent, signed: true, fractionDigits: digits)
  }

  package var gainPercentHelp: String? {
    guard metrics.gainPercent == nil else { return nil }
    if WorkbenchFormat.decimal(metrics.costBasis) == 0 {
      return L10n.text("Gain as a percentage cannot be calculated when the cost basis is zero.")
    }
    return L10n.text("The market value or cost basis is missing for the percentage gain.")
  }

  package init(holding: Holding, metrics: HoldingReportMetrics) {
    self.holding = holding
    self.metrics = metrics
  }
}

package func calculateLedgerDetail(
  _ target: LedgerDetailTarget, document: PortfolioDocument, options: OverviewOptions
) throws -> LedgerDetailReport {
  guard let owner = target.resolve(in: document) else {
    throw PortfolioCalculationError.unsupported(
      L10n.text("The account or portfolio no longer exists."))
  }
  guard options.accountId == nil, options.portfolioId == nil else {
    throw PortfolioCalculationError.unsupported(
      L10n.text("The detail view uses its own scope."))
  }
  try Task.checkCancellation()
  var options = options
  switch owner {
  case .account(let account):
    options.currency = account.currency
    let context = try preparePortfolioReport(
      document, scope: .account(account.id), options: options)
    return LedgerDetailReport(overview: try calculateScopedOverview(context))
  case .portfolio(let portfolio):
    options.from = options.date
    let scoped = try materializePortfolioReport(
      document, scope: .portfolio(portfolio.id, includeReferenceAccount: false))
    var overview = try calculateOverview(scoped, options: options)
    // All accounts in this materialized depot are internal balancing accounts.
    overview.balances.removeAll()
    let fx = try PortfolioFX(scoped)
    let positions = try overview.holdings.map { holding in
      try Task.checkCancellation()
      return LedgerReportPosition(
        holding: holding, metrics: try holdingReportMetrics(holding, overview: overview, fx: fx))
    }.sorted { lhs, rhs in
      switch (
        WorkbenchFormat.decimal(lhs.metrics.value), WorkbenchFormat.decimal(rhs.metrics.value)
      ) {
      case (.some(let left), .some(let right)) where left != right: return left > right
      case (.some, nil): return true
      case (nil, .some): return false
      default:
        return lhs.holding.name.localizedStandardCompare(rhs.holding.name) == .orderedAscending
      }
    }
    var result = LedgerDetailReport(overview: overview, positions: positions)
    if let reference = document.accounts.first(where: { $0.id == portfolio.referenceAccountId }) {
      try Task.checkCancellation()
      options.currency = reference.currency
      do {
        let account = try preparePortfolioReport(
          document, scope: .account(reference.id), options: options)
        let snapshot = try calculateScopedOverview(account)
        result.referenceBalance = snapshot.balances.first { $0.accountId == reference.id }
        result.referenceWarnings = snapshot.warnings
      } catch {
        try Task.checkCancellation()
        result.referenceWarnings = [error.localizedDescription]
      }
    }
    return result
  }
}
