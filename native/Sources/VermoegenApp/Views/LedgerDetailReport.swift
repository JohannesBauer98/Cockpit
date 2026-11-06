import Foundation
import PortfolioCore

enum LedgerDetailTarget: Hashable, Sendable {
  case account(String)
  case portfolio(String)

  init?(_ transaction: Transaction) {
    switch transaction.ownerType {
    case "account": self = .account(transaction.ownerId)
    case "portfolio": self = .portfolio(transaction.ownerId)
    default: return nil
    }
  }

  func resolve(in document: PortfolioDocument) -> LedgerDetailOwner? {
    switch self {
    case .account(let id):
      return document.accounts.first { $0.id == id }.map(LedgerDetailOwner.account)
    case .portfolio(let id):
      return document.portfolios.first { $0.id == id }.map(LedgerDetailOwner.portfolio)
    }
  }
}

struct LedgerOwnerNames: Sendable {
  private let names: [LedgerDetailTarget: String]

  init(_ document: PortfolioDocument) {
    names = Dictionary(
      document.accounts.map { (LedgerDetailTarget.account($0.id), $0.name) }
        + document.portfolios.map { (LedgerDetailTarget.portfolio($0.id), $0.name) },
      uniquingKeysWith: { first, _ in first })
  }

  subscript(target: LedgerDetailTarget) -> String? { names[target] }

  subscript(transaction: Transaction) -> String? {
    LedgerDetailTarget(transaction).flatMap { names[$0] }
  }
}

enum LedgerDetailOwner: Sendable {
  case account(Account)
  case portfolio(Portfolio)

  var target: LedgerDetailTarget {
    switch self {
    case .account(let account): .account(account.id)
    case .portfolio(let portfolio): .portfolio(portfolio.id)
    }
  }
}

struct LedgerDetailReport: Sendable {
  let overview: Overview
  var positions: [LedgerReportPosition] = []
  var referenceBalance: AccountBalance? = nil
  var referenceWarnings: [String] = []
}

struct LedgerReportPosition: Identifiable, Sendable {
  let holding: Holding
  let metrics: HoldingReportMetrics
  var id: String { holding.securityId }

  var gainPercentText: String {
    let digits = metrics.gainPercent.map { $0 != 0 && abs($0) < 0.01 } == true ? 2...10 : 2...2
    return WorkbenchFormat.percent(metrics.gainPercent, signed: true, fractionDigits: digits)
  }

  var gainPercentHelp: String? {
    guard metrics.gainPercent == nil else { return nil }
    if WorkbenchFormat.decimal(metrics.costBasis) == 0 {
      return L10n.text("Bei einem Einstand von 0 ist kein prozentualer Gewinn berechenbar.")
    }
    return L10n.text("Für den prozentualen Gewinn fehlt der Marktwert oder der Einstand.")
  }
}

func calculateLedgerDetail(
  _ target: LedgerDetailTarget, document: PortfolioDocument, options: OverviewOptions
) throws -> LedgerDetailReport {
  guard let owner = target.resolve(in: document) else {
    throw PortfolioCalculationError.unsupported(
      L10n.text("Das Konto oder Depot ist nicht mehr vorhanden."))
  }
  guard options.accountId == nil, options.portfolioId == nil else {
    throw PortfolioCalculationError.unsupported(
      L10n.text("Die Detailansicht verwendet ihren eigenen Bereich."))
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
