import PortfolioCore

let portfolioBookingTypes = [
  "BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND", "TRANSFER_OUT",
]
let accountBookingTypes = [
  "DEPOSIT", "REMOVAL", "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES",
  "TAX_REFUND", "TRANSFER_OUT",
]

struct BookingContext {
  var owner: LedgerDetailTarget? = nil
  var type: String? = nil
  var securityId: String? = nil
}

struct BookingDefaults: Equatable {
  let ownerType: String
  let ownerId: String
  let type: String
  let currency: String
  let peerAccountId: String
  let securityId: String

  init(_ document: PortfolioDocument, context: BookingContext?) {
    var selectedAccount: Account?
    var selectedPortfolio: Portfolio?
    switch context?.owner?.resolve(in: document) {
    case .account(let account): selectedAccount = account
    case .portfolio(let portfolio): selectedPortfolio = portfolio
    case nil: break
    }
    let portfolio = selectedPortfolio ?? document.portfolios.first { $0.retired != true }
    let account =
      selectedAccount
      ?? document.accounts.first { $0.retired != true } ?? document.accounts.first
    let type = context?.type ?? ""
    let canUseAccount = accountBookingTypes.contains(type)
    let canUsePortfolio = portfolioBookingTypes.contains(type)
    let accountOnly = canUseAccount && !canUsePortfolio
    let portfolioOnly = canUsePortfolio && !canUseAccount
    let hasPortfolioChoice = portfolio != nil
      || (!document.portfolios.isEmpty && (portfolioOnly || account == nil))
    let usePortfolio =
      selectedPortfolio != nil
      || (selectedAccount == nil && hasPortfolioChoice && (!accountOnly || account == nil))

    ownerType = usePortfolio ? "portfolio" : "account"
    ownerId = (usePortfolio ? portfolio?.id : account?.id) ?? ""
    let allowed = usePortfolio ? portfolioBookingTypes : accountBookingTypes
    self.type = allowed.contains(type) ? type : (usePortfolio ? "BUY" : "DEPOSIT")
    let peer =
      usePortfolio ? document.accounts.first { $0.id == portfolio?.referenceAccountId } : nil
    peerAccountId = peer?.id ?? ""
    currency = (usePortfolio ? peer?.currency : account?.currency) ?? document.baseCurrency
    securityId = document.securities.first { $0.id == context?.securityId }?.id ?? ""
  }
}

func securityBookingContext(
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

func editableTransaction(
  _ row: PortfolioCore.Transaction, in document: PortfolioDocument
) -> PortfolioCore.Transaction {
  guard row.ownerType == "account", ["BUY", "SELL"].contains(row.type), let group = row.crossEntryId
  else { return row }
  return document.transactions.first { $0.crossEntryId == group && $0.ownerType == "portfolio" }
    ?? row
}
