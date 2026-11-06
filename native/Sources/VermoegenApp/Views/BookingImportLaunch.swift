import Foundation
import PortfolioCore
import PortfolioIO

enum LedgerImportFormat: Sendable {
  case csv
  case pdf
}

struct BookingImportLaunch: Identifiable, Sendable {
  let id = UUID()
  let project: UUID
  let target: LedgerDetailTarget
  let format: LedgerImportFormat

  func initialTargets(in document: PortfolioDocument, project: UUID) -> BookingImportTargets? {
    guard self.project == project, let owner = target.resolve(in: document) else { return nil }
    switch owner {
    case .account(let account):
      return BookingImportTargets(accountId: account.id, portfolioId: nil)
    case .portfolio(let portfolio):
      let reference = document.accounts.first { $0.id == portfolio.referenceAccountId }
      return BookingImportTargets(accountId: reference?.id, portfolioId: portfolio.id)
    }
  }
}

struct BookingImportTargets: Equatable, Sendable {
  let accountId: String?
  let portfolioId: String?

  func context(
    in document: PortfolioDocument, currencyAccounts: [String: String] = [:],
    allowPortfolioOnly: Bool = false
  ) throws -> ImportContext {
    if let portfolioId, !document.portfolios.contains(where: { $0.id == portfolioId }) {
      throw ViewInputError("Das gewählte Zieldepot ist nicht mehr vorhanden.")
    }
    guard let accountId else {
      guard allowPortfolioOnly, let portfolioId else {
        throw ViewInputError("Wähle ein Zielkonto aus.")
      }
      return ImportContext(
        accountId: "", portfolioId: portfolioId, baseCurrency: document.baseCurrency,
        existingSecurities: document.securities)
    }
    guard let account = document.accounts.first(where: { $0.id == accountId }) else {
      throw ViewInputError("Das gewählte Zielkonto ist nicht mehr vorhanden.")
    }
    let mappedAccounts = currencyAccounts.filter { currency, id in
      currency != account.currency
        && document.accounts.contains { $0.id == id && $0.currency == currency }
    }
    return ImportContext(
      accountId: account.id, portfolioId: portfolioId, baseCurrency: document.baseCurrency,
      existingSecurities: document.securities, accountCurrency: account.currency,
      currencyAccountIds: mappedAccounts)
  }
}
