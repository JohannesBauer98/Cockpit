import AppContracts
import PortfolioCore

package let portfolioBookingTypes = [
  "BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND", "TRANSFER_OUT",
]

package let accountBookingTypes = [
  "DEPOSIT", "REMOVAL", "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES",
  "TAX_REFUND", "TRANSFER_OUT",
]

package struct BookingContext: Hashable {
  package var owner: LedgerDetailTarget? = nil
  package var type: String? = nil
  package var securityId: String? = nil

  package init(owner: LedgerDetailTarget? = nil, type: String? = nil, securityId: String? = nil) {
    self.owner = owner
    self.type = type
    self.securityId = securityId
  }
}

package struct BookingDefaults: Equatable {
  package let ownerType: String
  package let ownerId: String
  package let type: String
  package let currency: String
  package let peerAccountId: String
  package let securityId: String

  package init(_ document: PortfolioDocument, context: BookingContext?) {
    var selectedAccount: Account?
    var selectedPortfolio: Portfolio?
    switch context?.owner?.resolve(in: document) {
    case .account(let account) where account.retired != true: selectedAccount = account
    case .portfolio(let portfolio) where portfolio.retired != true: selectedPortfolio = portfolio
    case .account, .portfolio: break
    case nil: break
    }
    let portfolio = selectedPortfolio ?? document.portfolios.first { $0.retired != true }
    let account =
      selectedAccount
      ?? document.accounts.first { $0.retired != true }
    let type = context?.type ?? ""
    let canUseAccount = accountBookingTypes.contains(type)
    let canUsePortfolio = portfolioBookingTypes.contains(type)
    let accountOnly = canUseAccount && !canUsePortfolio
    let portfolioOnly = canUsePortfolio && !canUseAccount
    let hasPortfolioChoice =
      portfolio != nil
      || (!document.portfolios.isEmpty && (portfolioOnly || account == nil))
    let usePortfolio =
      selectedPortfolio != nil
      || (selectedAccount == nil && hasPortfolioChoice && (!accountOnly || account == nil))

    ownerType = usePortfolio ? "portfolio" : "account"
    ownerId = (usePortfolio ? portfolio?.id : account?.id) ?? ""
    let allowed = usePortfolio ? portfolioBookingTypes : accountBookingTypes
    self.type = allowed.contains(type) ? type : (usePortfolio ? "BUY" : "DEPOSIT")
    let peer =
      usePortfolio
      ? document.accounts.first { $0.id == portfolio?.referenceAccountId && $0.retired != true }
      : nil
    peerAccountId = peer?.id ?? ""
    currency = (usePortfolio ? peer?.currency : account?.currency) ?? document.baseCurrency
    securityId = document.securities.first { $0.id == context?.securityId }?.id ?? ""
  }
}

package func securityBookingTypes(in document: PortfolioDocument) -> [String] {
  let depot = document.portfolios.isEmpty ? [] : ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"]
  guard !document.accounts.isEmpty else { return depot }
  return (depot.isEmpty ? [] : ["BUY", "SELL"]) + ["DIVIDENDS"] + depot
}

package func securityBookingContext(
  _ security: Security, type: String, scope: ReportScopeSelection, document: PortfolioDocument
) -> BookingContext {
  let owner: LedgerDetailTarget?
  switch (type, scope) {
  case ("DIVIDENDS", .account(let id)):
    owner = .account(id)
  case ("DIVIDENDS", .portfolio(let id)):
    owner = document.portfolios.first { $0.id == id }?.referenceAccountId.map {
      .account($0)
    }
  case (_, .portfolio(let id)):
    owner = .portfolio(id)
  default:
    owner = nil
  }
  return BookingContext(owner: owner, type: type, securityId: security.id)
}

package func editableTransaction(
  _ row: PortfolioCore.Transaction, in document: PortfolioDocument
) -> PortfolioCore.Transaction {
  guard row.ownerType == "account", ["BUY", "SELL"].contains(row.type), let group = row.crossEntryId
  else { return row }
  return document.transactions.first { $0.crossEntryId == group && $0.ownerType == "portfolio" }
    ?? row
}
