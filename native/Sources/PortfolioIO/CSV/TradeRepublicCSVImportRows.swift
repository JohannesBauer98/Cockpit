import PDFAdapters
import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let tradeRepublicCSVDeposits: Set<String> = [
  "CUSTOMER_INBOUND", "CUSTOMER_INPAYMENT", "TRANSFER_INBOUND", "TRANSFER_INSTANT_INBOUND",
]

private let tradeRepublicCSVCashBySign: Set<String> = [
  "ADDITIONAL_INCOME", "BENEFITS_SAVEBACK", "BOND_ACCRUED_INTEREST", "BONUS", "CAPITAL_INC_CASH",
  "CARD_ORDERING_FEE", "CARD_TRANSACTION", "CARD_TRANSACTION_INTERNATIONAL",
  "CARD_TRANSACTION_REFUND", "CARD_TRANSACTION_REFUND_REVERSAL", "CFD_ORDER", "CITI_TRADING",
  "COMPENSATION", "CRYPTO_TRADING", "CUSTOMER_INPAYMENT_REVERSAL", "EARLY_REDEMPTION",
  "EXCHANGE", "FEE", "GENERAL_INBOUND", "GIFT", "INSTRUCTION", "KINDERGELD_BONUS",
  "LIQUIDATION_PROCEEDS", "MANUAL", "MANUAL_CASH_TRANSFER", "MERGER", "OFFER", "OTHER_EXECUTION",
  "PAYMENT", "PEA_MARKETING", "REFERRAL", "STOCKPERK", "TAX", "TRADING_CITI",
  "TRANSFER_DIRECT_DEBIT_INBOUND", "TRANSFER_IN", "TRANSFER_INSTANT_OUTBOUND", "TRANSFER_OUT",
  "TRANSFER_OUTBOUND", "VIBAN_TRANSFER_INBOUND", "VIBAN_TRANSFER_OUTBOUND",
]

func appendTradeRepublicCSVRow(
  _ row: TradeRepublicCSVRow, line: Int, filename: String, context: ImportContext,
  result: inout ImportPreview
) throws -> TradeRepublicCSVDividend? {
  let type = row.type
  switch (row.category, type) {
  case ("TRADING", "BUY"), ("CASH", "PRIVATE_MARKET_BUY"):
    try appendTradeRepublicCSVTrade(row, buying: true, context: context, result: &result)
  case ("TRADING", "SELL"), ("CASH", "PRIVATE_MARKET_SELL"):
    try appendTradeRepublicCSVTrade(row, buying: false, context: context, result: &result)
  case ("CASH", "FINAL_MATURITY"), ("CASH", "TILG"):
    try row.requireNoFX()
    guard row.amount > 0, row.net >= 0, row.tax <= 0, row.fee == 0 else { throw tradeRepublicCSVConflict }
    let security = try row.security(&result, context)
    try row.append("SELL", amount: row.net, shares: row.shares, security: security,
                   units: row.charge("TAX", value: row.tax), context: context, result: &result)
  case ("CASH", "DIVIDEND"), ("CASH", "DISTRIBUTION"), ("CASH", "DIVIDEND_EQUIVALENT_PAYMENT"):
    return try appendTradeRepublicCSVIncome(row, type: "DIVIDENDS", line: line, context: context, result: &result)
  case ("CASH", "INTEREST_PAYMENT"):
    return try appendTradeRepublicCSVIncome(
      row, type: row.name.isEmpty ? "INTEREST" : "DIVIDENDS", line: line, context: context,
      result: &result, allowsCorrection: false)
  case ("CASH", "EARNINGS"):
    try row.requireNoFX()
    guard row.fee == 0, row.tax <= 0, row.amount >= 0 else { throw tradeRepublicCSVConflict }
    if row.net == 0 {
      appendTradeRepublicCSVSkip(row, line: line, filename: filename,
                                reason: "Kein Zahlungsbetrag nach Steuer", result: &result)
    } else if row.net < 0 {
      let security = try row.security(&result, context)
      try row.append("TAXES", amount: -row.net, shares: row.shares, security: security,
                     context: context, result: &result)
    } else {
      return try appendTradeRepublicCSVIncome(
        row, type: "DIVIDENDS", line: line, context: context, result: &result, allowsCorrection: false)
    }
  case ("CASH", "TAX_OPTIMIZATION"), ("CASH", "PRE_DETERMINED_TAX_BASE"), ("CASH", "SEC_ACCOUNT"):
    try row.requireNoFX()
    guard row.amount == 0, row.fee == 0 else { throw tradeRepublicCSVConflict }
    if row.tax == 0 {
      appendTradeRepublicCSVSkip(row, line: line, filename: filename,
                                reason: "Kein Steuerbetrag", result: &result)
    } else {
      let security = type == "TAX_OPTIMIZATION" ? nil : try row.security(&result, context)
      try row.append(row.tax > 0 ? "TAX_REFUND" : "TAXES", amount: abs(row.tax),
                     shares: security == nil ? 0 : row.shares, security: security,
                     context: context, result: &result)
    }
  case ("CASH", _) where tradeRepublicCSVDeposits.contains(type):
    try row.requireNoFX()
    guard row.amount >= 0, row.fee <= 0, row.tax == 0, row.net >= 0 else { throw tradeRepublicCSVConflict }
    try row.append("DEPOSIT", amount: row.amount, context: context, result: &result)
    if row.fee != 0 {
      try row.append("FEES", amount: -row.fee, context: context, result: &result)
    }
  case ("CASH", "CUSTOMER_OUTBOUND_REQUEST"):
    try row.requireNoFX()
    guard row.amount <= 0, row.fee <= 0, row.tax <= 0 else { throw tradeRepublicCSVConflict }
    try row.append("REMOVAL", amount: -row.net, context: context, result: &result)
  case ("CASH", _) where tradeRepublicCSVCashBySign.contains(type):
    try row.requireNoFX()
    guard row.fee == 0, row.tax == 0 else { throw tradeRepublicCSVConflict }
    try row.append(row.amount >= 0 ? "DEPOSIT" : "REMOVAL", amount: abs(row.amount),
                   context: context, result: &result)
  case ("CORPORATE_ACTION", "REDEMPTION"), ("CORPORATE_ACTION", "FINAL_MATURITY"),
       ("CORPORATE_ACTION", "WARRANT_EXERCISE"):
    try row.requireNoFX()
    guard row.amount == 0, row.fee == 0, row.tax == 0 else { throw tradeRepublicCSVConflict }
    appendTradeRepublicCSVSkip(row, line: line, filename: filename,
                              reason: "Kapitalmaßnahme ist eine Information. Die Zahlung steht in einer separaten Buchungszeile.",
                              result: &result)
  case ("CORPORATE_ACTION", "SPLIT"):
    throw PortfolioIOError.invalid("Aktiensplit bitte separat mit dem Split-Assistenten erfassen.")
  default:
    throw PortfolioIOError.invalid("Nicht unterstützter Buchungstyp \(row.category) / \(row.type)")
  }
  return nil
}

private let tradeRepublicCSVConflict = PortfolioIOError.invalid(
  "Betrag, Gebühren und Steuern passen nicht zum Buchungstyp.")

private func appendTradeRepublicCSVTrade(
  _ row: TradeRepublicCSVRow, buying: Bool, context: ImportContext, result: inout ImportPreview
) throws {
  guard (buying ? row.amount < 0 : row.amount > 0), row.fee <= 0, row.tax <= 0 else {
    throw tradeRepublicCSVConflict
  }
  let security = try row.security(&result, context)
  let fxUnit = try row.fx(for: security, result: &result).map { [$0.unit] } ?? []
  if !buying, row.net < 0 {
    // PP represents a sale with negative net proceeds as a gross sale and separate charges.
    try row.append("SELL", amount: row.amount, shares: row.shares, security: security,
                   units: fxUnit, context: context, result: &result)
    for (type, charge) in [("FEES", row.fee), ("TAXES", row.tax)] where charge != 0 {
      try row.append(type, amount: -charge, shares: row.shares, security: security,
                     context: context, result: &result)
    }
  } else {
    try row.append(buying ? "BUY" : "SELL", amount: abs(row.net), shares: row.shares, security: security,
                   units: row.charge("FEE", value: row.fee) + row.charge("TAX", value: row.tax) + fxUnit,
                   context: context, result: &result)
  }
}

private func appendTradeRepublicCSVIncome(
  _ row: TradeRepublicCSVRow, type: String, line: Int, context: ImportContext,
  result: inout ImportPreview, allowsCorrection: Bool = true
) throws -> TradeRepublicCSVDividend? {
  let security = type == "DIVIDENDS" ? try row.security(&result, context) : nil
  let fx: TradeRepublicCSVFX?
  if let security { fx = try row.fx(for: security, result: &result) }
  else {
    try row.requireNoFX()
    fx = nil
  }
  if allowsCorrection, row.amount < 0, let security {
    guard row.net <= 0, row.fee >= 0, row.tax >= 0 else { throw tradeRepublicCSVConflict }
    return TradeRepublicCSVDividend(row: row, security: security, fx: fx, line: line, transactionID: nil)
  }
  guard row.amount >= 0, row.net >= 0, row.fee == 0, row.tax <= 0 else {
    throw tradeRepublicCSVConflict
  }
  try row.append(type, amount: row.net, shares: security == nil ? 0 : row.shares, security: security,
                 units: row.charge("TAX", value: row.tax) + (fx.map { [$0.unit] } ?? []),
                 context: context, result: &result)
  return security.map {
    TradeRepublicCSVDividend(row: row, security: $0, fx: fx, line: line,
                             transactionID: result.transactions.last?.id)
  }
}

private func appendTradeRepublicCSVSkip(
  _ row: TradeRepublicCSVRow, line: Int, filename: String, reason: String, result: inout ImportPreview
) {
  var skipped = ImportSkippedItem(
    reason: reason, date: row.date, amount: tradeRepublicCSVDecimal(abs(row.amount)),
    currency: row.currency, shares: tradeRepublicCSVDecimal(row.shares, factor: 100_000_000),
    isin: row.assetClass == "CRYPTO" || row.symbol.isEmpty ? nil : row.symbol)
  skipped.sourceFilename = filename
  if result.skippedItems == nil { result.skippedItems = [] }
  result.skippedItems?.append(skipped)
  result.warnings.append("Trade-Republic-Zeile \(line): \(reason)")
}

struct TradeRepublicCSVFX: Hashable {
  let amount: Int64
  let foreign: Int64
  let currency: String
  let foreignCurrency: String
  let rate: Decimal
  let scale: Int

  var inverted: Self {
    Self(amount: -amount, foreign: -foreign, currency: currency, foreignCurrency: foreignCurrency,
         rate: rate, scale: scale)
  }

  var unit: TransactionUnit {
    TransactionUnit(
      type: "GROSS_VALUE", amount: tradeRepublicCSVDecimal(abs(amount)), currency: currency,
      forexAmount: tradeRepublicCSVDecimal(abs(foreign)), forexCurrency: foreignCurrency,
      exchangeRate: decimalString(rate))
  }
}

struct TradeRepublicCSVDividend {
  struct Key: Hashable {
    let security: String
    let currency: String
    let shares: Int64
    let amount: Int64
    let fee: Int64
    let tax: Int64
    let fx: TradeRepublicCSVFX?
  }

  let key: Key
  let line: Int
  let date: String
  let transactionID: String?

  init(row: TradeRepublicCSVRow, security: Security, fx: TradeRepublicCSVFX?, line: Int,
       transactionID: String?) {
    let correction = transactionID == nil
    key = Key(
      security: security.id, currency: row.currency, shares: row.shares,
      amount: correction ? -row.net : row.net, fee: correction ? row.fee : -row.fee,
      tax: correction ? row.tax : -row.tax, fx: correction ? fx?.inverted : fx)
    self.line = line
    date = row.date
    self.transactionID = transactionID
  }
}

func reconcileTradeRepublicCSVDividends(
  _ dividends: [TradeRepublicCSVDividend], in result: inout ImportPreview
) {
  let sorted = dividends.sorted {
    ($0.date, $0.transactionID == nil ? 1 : 0, $0.line)
      < ($1.date, $1.transactionID == nil ? 1 : 0, $1.line)
  }
  var originals: [TradeRepublicCSVDividend.Key: [String]] = [:]
  var pairedIDs: Set<String> = []
  for dividend in sorted {
    if let id = dividend.transactionID {
      originals[dividend.key, default: []].append(id)
    } else if let original = originals[dividend.key]?.popLast() {
      pairedIDs.insert(original)
      result.warnings.append("Trade-Republic-Zeile \(dividend.line): Dividende und passende Gegenbuchung wurden miteinander verrechnet.")
    } else {
      result.errors.append("Trade-Republic-Zeile \(dividend.line): Keine passende ursprüngliche Dividende in dieser Datei. Bereits importierte Dividende anhand des Belegs prüfen.")
    }
  }
  result.transactions.removeAll { pairedIDs.contains($0.id) }
}
