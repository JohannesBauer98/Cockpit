import Foundation
import PortfolioCore
import PortfolioIO

enum LedgerImportFormat: Sendable {
  case csv
  case pdf
}

enum BookingCSVTransferMode: String, CaseIterable, Identifiable, Sendable {
  case none = "Keine Überträge"
  case account = "Kontoumbuchungen"
  case portfolio = "Depotüberträge"
  var id: Self { self }
  var title: String { L10n.legacyText(rawValue) }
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

  func csvTransfers(
    in document: PortfolioDocument, mode: BookingCSVTransferMode,
    secondaryAccountId: String?, secondaryPortfolioId: String?
  ) throws -> CSVTransferTargets? {
    switch mode {
    case .none: return nil
    case .account:
      guard let accountId, let secondaryAccountId, accountId != secondaryAccountId,
        let primary = document.accounts.first(where: { $0.id == accountId }),
        let secondary = document.accounts.first(where: { $0.id == secondaryAccountId })
      else { throw ViewInputError(L10n.text("Choose two different existing cash accounts for the transfer.")) }
      return .accounts(primary: primary, secondary: secondary)
    case .portfolio:
      guard let portfolioId, let secondaryPortfolioId, portfolioId != secondaryPortfolioId,
        let primary = document.portfolios.first(where: { $0.id == portfolioId }),
        let secondary = document.portfolios.first(where: { $0.id == secondaryPortfolioId })
      else { throw ViewInputError(L10n.text("Choose two different existing portfolios for the transfer.")) }
      return .portfolios(primary: primary, secondary: secondary)
    }
  }

  func context(
    in document: PortfolioDocument, currencyAccounts: [String: String] = [:],
    pdfTransferAccountId: String? = nil,
    allowPortfolioOnly: Bool = false
  ) throws -> ImportContext {
    if let portfolioId, !document.portfolios.contains(where: { $0.id == portfolioId }) {
      throw ViewInputError(L10n.text("The selected portfolio no longer exists."))
    }
    guard let accountId else {
      guard allowPortfolioOnly, let portfolioId, pdfTransferAccountId == nil else {
        throw ViewInputError(L10n.text("Choose a destination account."))
      }
      return ImportContext(
        accountId: "", portfolioId: portfolioId, baseCurrency: document.baseCurrency,
        existingSecurities: document.securities)
    }
    guard let account = document.accounts.first(where: { $0.id == accountId }) else {
      throw ViewInputError(L10n.text("The selected account no longer exists.", key: "import.missingDestinationAccount"))
    }
    let mappedAccounts = currencyAccounts.filter { currency, id in
      currency != account.currency
        && document.accounts.contains { $0.id == id && $0.currency == currency }
    }
    let pdfTransferAccount: Account?
    if let id = pdfTransferAccountId {
      guard id != account.id,
        let target = document.accounts.first(where: { $0.id == id && $0.currency == account.currency })
      else { throw ViewInputError(L10n.text("Select a different counterpart account in the same currency.")) }
      pdfTransferAccount = target
    } else {
      pdfTransferAccount = nil
    }
    return ImportContext(
      accountId: account.id, portfolioId: portfolioId, baseCurrency: document.baseCurrency,
      existingSecurities: document.securities, accountCurrency: account.currency,
      currencyAccountIds: mappedAccounts, pdfTransferAccount: pdfTransferAccount)
  }
}
