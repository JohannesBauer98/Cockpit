import AppContracts
import Foundation
import PortfolioCore

package struct PreparedBooking {
  package let transaction: Transaction
  package let targetAmount: String?

  package init(transaction: Transaction, targetAmount: String? = nil) {
    self.transaction = transaction
    self.targetAmount = targetAmount
  }
}

/// Shared validation and preservation rules for the Mac and iPhone booking editors.
package struct BookingSettlementDraft {
  package var ownerType, ownerId, type: String
  package var date: Date
  package var time, amount, currency, shares, securityId, note: String
  package var peer, target, targetAmount, fee, tax: String
  package var foreignGross: ForeignGrossDraft
  package var exDate: DividendExDateDraft
  package var trade: BookingTradeDraft

  package init(
    ownerType: String, ownerId: String, type: String, date: Date, time: String,
    amount: String, currency: String, shares: String, securityId: String,
    note: String, peer: String, target: String, targetAmount: String, fee: String,
    tax: String, foreignGross: ForeignGrossDraft, exDate: DividendExDateDraft,
    trade: BookingTradeDraft
  ) {
    self.ownerType = ownerType
    self.ownerId = ownerId
    self.type = type
    self.date = date
    self.time = time
    self.amount = amount
    self.currency = currency
    self.shares = shares
    self.securityId = securityId
    self.note = note
    self.peer = peer
    self.target = target
    self.targetAmount = targetAmount
    self.fee = fee
    self.tax = tax
    self.foreignGross = foreignGross
    self.exDate = exDate
    self.trade = trade
  }

  package static func counterpart(of row: Transaction?, in document: PortfolioDocument) -> Transaction? {
    guard let row, row.ownerType == "account", let group = row.crossEntryId,
          ["TRANSFER_IN", "TRANSFER_OUT"].contains(row.type) else { return nil }
    return document.transactions.first {
      $0.crossEntryId == group && $0.id != row.id && $0.ownerType == "account"
    }
  }

  package static func tradeCounterpart(of row: Transaction?, in document: PortfolioDocument) -> Transaction? {
    guard let row, row.ownerType == "portfolio", ["BUY", "SELL"].contains(row.type),
      let group = row.crossEntryId
    else { return nil }
    return document.transactions.first {
      $0.crossEntryId == group && $0.id != row.id && $0.ownerType == "account"
        && $0.type == row.type
    }
  }

  package static func editableCharges(_ row: Transaction?) -> Bool {
    let units = row?.units.filter { $0.type == "FEE" || $0.type == "TAX" } ?? []
    return Set(units.map(\.type)).count == units.count
      && units.allSatisfy {
        $0.forexCurrency == nil && $0.forexAmount == nil && $0.exchangeRate == nil
          && $0.currency == row?.currency
      }
  }

  package static func showsCharges(type: String, portfolio: Bool, original: Transaction?) -> Bool {
    (portfolio && ["BUY", "SELL"].contains(type)) || type == "DIVIDENDS"
      || original?.units.contains(where: { $0.type == "FEE" || $0.type == "TAX" }) == true
  }

  package func prepare(in document: PortfolioDocument, original row: Transaction?) throws -> PreparedBooking {
    let isPortfolio = ownerType == "portfolio"
    let isTrade = isPortfolio && ["BUY", "SELL"].contains(type)
    let includesSecurity = isPortfolio || type == "DIVIDENDS" || row?.securityId != nil
    let showUnits = Self.showsCharges(type: type, portfolio: isPortfolio, original: row)
    let editableUnits = Self.editableCharges(row)
    let usesQuote = isTrade && trade.calculatesFromQuote && editableUnits
    let foreignPair = ForeignGrossDraft.pair(type: type,
      securityCurrency: document.securities.first { $0.id == securityId }?.currency, bookingCurrency: currency)
    let linkedTransfer = Self.counterpart(of: row, in: document)
    let linkedTrade = Self.tradeCounterpart(of: row, in: document)
    let targetCurrency = linkedTransfer?.currency ?? document.accounts.first { $0.id == target }?.currency
    guard !ownerId.isEmpty else {
      throw ViewInputError(L10n.text("Select an account or portfolio."))
    }
    if isPortfolio || type == "DIVIDENDS" {
      guard !securityId.isEmpty else { throw ViewInputError(L10n.text("Select a security.")) }
    }
    if row == nil && isTrade && !document.accounts.contains(where: { $0.id == peer }) {
      throw ViewInputError(L10n.text("Select a reference account."))
    }
    if row == nil && type == "TRANSFER_OUT" && target.isEmpty {
      throw ViewInputError(L10n.text("Select a destination for the transfer."))
    }
    let currency = try WorkbenchFormat.validatedCurrency(currency)
    let calculation = usesQuote ? try trade.calculate(type: type, shares: shares, fees: fee,
      taxes: tax, rate: foreignPair == nil ? nil : foreignGross.rate) : nil
    if isTrade && row == nil,
      document.accounts.first(where: { $0.id == peer })?.currency != currency
    {
      throw ViewInputError(L10n.text("The currency must match the reference account."))
    }
    if isTrade, row != nil, linkedTrade != nil,
      document.accounts.first(where: { $0.id == peer })?.currency != currency
    {
      throw ViewInputError(
        L10n.text("Choose a %@ reference account for this %@ transaction.", currency, currency))
    }
    let enteredAmount =
      try calculation?.total
      ?? (row?.amount == amount
        ? amount
        : WorkbenchFormat.localizedDecimal(
          amount, label: L10n.text("Amount"), fractionDigits: 2))
    let amount =
      if let row, WorkbenchFormat.decimal(row.amount) == WorkbenchFormat.decimal(enteredAmount) {
        row.amount
      } else { enteredAmount }
    if isTrade && row == nil && (WorkbenchFormat.decimal(amount) ?? 0) <= 0 {
      throw ViewInputError(L10n.text("The settlement amount must be greater than zero."))
    }
    let shares = try WorkbenchFormat.localizedDecimal(
      shares.isEmpty ? "0" : shares, label: L10n.text("Shares"))
    if isPortfolio && (WorkbenchFormat.decimal(shares) ?? 0) <= 0 {
      throw ViewInputError(L10n.text("The number of shares must be greater than zero."))
    }
    var units = row?.units ?? []
    if showUnits && editableUnits {
      units = try editedTransactionCharges(units, fee: fee, tax: tax, currency: currency)
    }
    let counterpartAmount: String?
    if let targetCurrency, targetCurrency != currency,
      linkedTransfer != nil || (row == nil && type == "TRANSFER_OUT" && !isPortfolio)
    {
      let label =
        linkedTransfer == nil ? L10n.text("Destination Amount") : L10n.text("Counter Amount")
      let amount = try WorkbenchFormat.localizedDecimal(
        targetAmount, label: label, fractionDigits: 2)
      if let linkedTransfer,
        WorkbenchFormat.decimal(linkedTransfer.amount) == WorkbenchFormat.decimal(amount)
      {
        counterpartAmount = linkedTransfer.amount
      } else {
        counterpartAmount = amount
      }
    } else {
      counterpartAmount = nil
    }
    let date = try WorkbenchFormat.transactionDate(date, time: time, preserving: row?.date)
    var transaction = PortfolioCore.Transaction(
      id: row?.id ?? UUID().uuidString, ownerType: ownerType, ownerId: ownerId, type: type,
      date: date, amount: amount, currency: currency, shares: shares,
      securityId: includesSecurity ? nonempty(securityId) : nil, note: nonempty(note),
      crossEntryId: row?.crossEntryId,
      units: units, sourcePath: row?.sourcePath,
      exDate: !isPortfolio && type == "DIVIDENDS" ? exDate.value : row?.exDate)
    var gross = foreignGross
    if let calculation, foreignPair != nil { gross.amount = calculation.gross }
    try gross.apply(to: &transaction, original: row, pair: foreignPair)
    return PreparedBooking(transaction: transaction, targetAmount: counterpartAmount)
  }
}
