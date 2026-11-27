import AppContracts
import Foundation
import PortfolioCore

package func ledgerAccountCurrencyIsLocked(_ id: String?, in document: PortfolioDocument) -> Bool {
  guard let id else { return false }
  return document.transactions.contains { $0.ownerType == "account" && $0.ownerId == id }
}

package func saveLedgerAccount(
  id: String?, name: String, currency: String, note: String?, retired: Bool,
  in document: inout PortfolioDocument
) throws {
  let code = try WorkbenchFormat.validatedCurrency(currency)
  if let id {
    guard let index = document.accounts.firstIndex(where: { $0.id == id }) else {
      throw missingLedgerOwner()
    }
    if document.accounts[index].currency != code && ledgerAccountCurrencyIsLocked(id, in: document) {
      throw ViewInputError(L10n.text("The account currency is fixed once transactions exist."))
    }
    document.accounts[index].name = name
    document.accounts[index].currency = code
    document.accounts[index].note = note
    document.accounts[index].retired = retired
  } else {
    var account = Account(id: UUID().uuidString, name: name, currency: code)
    account.note = note
    account.retired = retired
    document.accounts.append(account)
  }
}

package func saveLedgerPortfolio(
  id: String?, name: String, reference: String?, note: String?, retired: Bool,
  in document: inout PortfolioDocument
) throws {
  if let id {
    guard let index = document.portfolios.firstIndex(where: { $0.id == id }) else {
      throw missingLedgerOwner()
    }
    document.portfolios[index].name = name
    document.portfolios[index].referenceAccountId = reference
    document.portfolios[index].note = note
    document.portfolios[index].retired = retired
  } else {
    var portfolio = Portfolio(id: UUID().uuidString, name: name)
    portfolio.referenceAccountId = reference
    portfolio.note = note
    portfolio.retired = retired
    document.portfolios.append(portfolio)
  }
}

package func removeLedgerOwner(
  _ target: LedgerDetailTarget, from document: inout PortfolioDocument
) throws {
  guard target.resolve(in: document) != nil else { throw missingLedgerOwner() }
  switch target {
  case .account(let id):
    guard
      !document.transactions.contains(where: { $0.ownerType == "account" && $0.ownerId == id }),
      !document.portfolios.contains(where: { $0.referenceAccountId == id }),
      !document.plans.contains(where: { $0.accountId == id })
    else {
      throw ViewInputError(L10n.text("Transactions, portfolios or investment plans use this account."))
    }
    if let group = document.portfolioGroups?.first(where: { $0.accountIds.contains(id) }) {
      throw ViewInputError(L10n.text("The account belongs to the “%@” account group.", group.name))
    }
    document.accounts.removeAll { $0.id == id }
    for index in document.taxonomies.indices {
      removeAssignments(id, in: &document.taxonomies[index].root)
    }
  case .portfolio(let id):
    guard
      !document.transactions.contains(where: { $0.ownerType == "portfolio" && $0.ownerId == id }),
      !document.plans.contains(where: { $0.portfolioId == id })
    else {
      throw ViewInputError(L10n.text("Transactions or investment plans use this portfolio."))
    }
    if let group = document.portfolioGroups?.first(where: { $0.portfolioIds.contains(id) }) {
      throw ViewInputError(L10n.text("The portfolio belongs to the “%@” account group.", group.name))
    }
    document.portfolios.removeAll { $0.id == id }
  }
}

private func missingLedgerOwner() -> ViewInputError {
  ViewInputError(L10n.text("The account or portfolio no longer exists."))
}

package func removeAssignments(_ id: String, in category: inout Classification) {
  category.assignments.removeAll { $0.vehicleId == id }
  for index in category.children.indices {
    removeAssignments(id, in: &category.children[index])
  }
}
