import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package enum LedgerDetailTarget: Hashable, Sendable {
  case account(String)
  case portfolio(String)

  package init?(_ transaction: Transaction) {
    switch transaction.ownerType {
    case "account": self = .account(transaction.ownerId)
    case "portfolio": self = .portfolio(transaction.ownerId)
    default: return nil
    }
  }

  package func resolve(in document: PortfolioDocument) -> LedgerDetailOwner? {
    switch self {
    case .account(let id):
      return document.accounts.first { $0.id == id }.map(LedgerDetailOwner.account)
    case .portfolio(let id):
      return document.portfolios.first { $0.id == id }.map(LedgerDetailOwner.portfolio)
    }
  }
}

package struct LedgerOwnerNames: Sendable {
  private let names: [LedgerDetailTarget: String]

  package init(_ document: PortfolioDocument) {
    names = Dictionary(
      document.accounts.map { (LedgerDetailTarget.account($0.id), $0.name) }
        + document.portfolios.map { (LedgerDetailTarget.portfolio($0.id), $0.name) },
      uniquingKeysWith: { first, _ in first })
  }

  package subscript(target: LedgerDetailTarget) -> String? { names[target] }

  package subscript(transaction: Transaction) -> String? {
    LedgerDetailTarget(transaction).flatMap { names[$0] }
  }
}

package enum LedgerDetailOwner: Sendable {
  case account(Account)
  case portfolio(Portfolio)

  package var target: LedgerDetailTarget {
    switch self {
    case .account(let account): .account(account.id)
    case .portfolio(let portfolio): .portfolio(portfolio.id)
    }
  }
}
