import Foundation
import PortfolioCore

enum LedgerDetailTarget: Hashable, Sendable {
  case account(String)
  case portfolio(String)

  func resolve(in document: PortfolioDocument) -> LedgerDetailOwner? {
    switch self {
    case .account(let id):
      return document.accounts.first { $0.id == id }.map(LedgerDetailOwner.account)
    case .portfolio(let id):
      return document.portfolios.first { $0.id == id }.map(LedgerDetailOwner.portfolio)
    }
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
  var referenceBalance: AccountBalance? = nil
  var referenceWarnings: [String] = []
}

func calculateLedgerDetail(
  _ target: LedgerDetailTarget, document: PortfolioDocument, options: OverviewOptions
) throws -> LedgerDetailReport {
  guard let owner = target.resolve(in: document) else {
    throw PortfolioCalculationError.unsupported("Das Konto oder Depot ist nicht mehr vorhanden.")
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
    let context = try preparePortfolioReport(
      document, scope: .portfolio(portfolio.id, includeReferenceAccount: false), options: options)
    var result = LedgerDetailReport(overview: try calculateScopedOverview(context))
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
