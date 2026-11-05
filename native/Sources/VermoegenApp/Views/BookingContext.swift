import PortfolioCore

let portfolioBookingTypes = [
  "BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND", "TRANSFER_OUT",
]
let accountBookingTypes = [
  "DEPOSIT", "REMOVAL", "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES",
  "TAX_REFUND", "TRANSFER_OUT",
]

struct BookingContext {
  var ownerId: String? = nil
  var type: String? = nil
}

struct BookingDefaults: Equatable {
  let ownerType: String
  let ownerId: String
  let type: String
  let currency: String
  let peerAccountId: String

  init(_ document: PortfolioDocument, context: BookingContext?) {
    let selectedAccount = context?.ownerId.flatMap { id in
      document.accounts.first { $0.id == id }
    }
    let selectedPortfolio = context?.ownerId.flatMap { id in
      document.portfolios.first { $0.id == id }
    }
    let portfolio =
      selectedPortfolio
      ?? document.portfolios.first { $0.retired != true } ?? document.portfolios.first
    let account =
      selectedAccount
      ?? document.accounts.first { $0.retired != true } ?? document.accounts.first
    let type = context?.type ?? ""
    let accountOnly = accountBookingTypes.contains(type) && !portfolioBookingTypes.contains(type)
    let usePortfolio =
      selectedPortfolio != nil
      || (selectedAccount == nil && portfolio != nil && (!accountOnly || account == nil))

    ownerType = usePortfolio ? "portfolio" : "account"
    ownerId = (usePortfolio ? portfolio?.id : account?.id) ?? ""
    let allowed = usePortfolio ? portfolioBookingTypes : accountBookingTypes
    self.type = allowed.contains(type) ? type : (usePortfolio ? "BUY" : "DEPOSIT")
    let peer =
      usePortfolio ? document.accounts.first { $0.id == portfolio?.referenceAccountId } : nil
    peerAccountId = peer?.id ?? ""
    currency = (usePortfolio ? peer?.currency : account?.currency) ?? document.baseCurrency
  }
}

func editableTransaction(
  _ row: PortfolioCore.Transaction, in document: PortfolioDocument
) -> PortfolioCore.Transaction {
  guard row.ownerType == "account", ["BUY", "SELL"].contains(row.type), let group = row.crossEntryId
  else { return row }
  return document.transactions.first { $0.crossEntryId == group && $0.ownerType == "portfolio" }
    ?? row
}
