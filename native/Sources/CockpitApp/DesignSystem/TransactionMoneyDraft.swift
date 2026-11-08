import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package func editedTransactionCharges(
  _ units: [TransactionUnit], fee: String, tax: String, currency: String
) throws -> [TransactionUnit] {
  var result = units
  for (type, text, label) in [("FEE", fee, L10n.text("Fee")), ("TAX", tax, L10n.text("Tax"))] {
    let index = result.firstIndex { $0.type == type }
    let value = WorkbenchFormat.trimmed(text)
    if value.isEmpty {
      if let index { result.remove(at: index) }
      continue
    }
    if let index, result[index].currency == currency, result[index].amount == value { continue }
    let amount = try WorkbenchFormat.localizedDecimal(value, label: label, fractionDigits: 2)
    if let index, result[index].currency == currency,
      WorkbenchFormat.decimal(result[index].amount) == WorkbenchFormat.decimal(amount)
    {
      continue
    }
    if WorkbenchFormat.decimal(amount) == 0 {
      if let index { result.remove(at: index) }
    } else {
      let unit = TransactionUnit(type: type, amount: amount, currency: currency)
      if let index { result[index] = unit } else { result.append(unit) }
    }
  }
  return result
}

package struct ForeignGrossDraft: Equatable {
  package var amount = ""
  package var rate = ""

  package init(original: PortfolioCore.Transaction? = nil, pair: CurrencyPair? = nil) {
    guard let pair,
      let unit = original?.units.first(where: {
        $0.type == "GROSS_VALUE" && $0.forexCurrency == pair.base && $0.currency == pair.quote
      })
    else { return }
    amount = unit.forexAmount ?? ""
    rate = unit.exchangeRate ?? ""
  }

  package static func pair(
    type: String, securityCurrency: String?, bookingCurrency: String
  ) -> CurrencyPair? {
    guard ["BUY", "SELL", "DIVIDENDS"].contains(type),
      let securityCurrency,
      let booking = try? WorkbenchFormat.validatedCurrency(bookingCurrency),
      securityCurrency != booking
    else { return nil }
    return CurrencyPair(base: securityCurrency, quote: booking)
  }

  package func apply(
    to transaction: inout PortfolioCore.Transaction, original: PortfolioCore.Transaction?,
    pair: CurrencyPair?
  ) throws {
    guard ["BUY", "SELL", "DIVIDENDS"].contains(transaction.type) else { return }
    let indices = transaction.units.indices.filter { transaction.units[$0].type == "GROSS_VALUE" }
    let financialChange =
      original.map { old in
        old.currency != transaction.currency || old.securityId != transaction.securityId
          || WorkbenchFormat.decimal(old.amount) != WorkbenchFormat.decimal(transaction.amount)
          || chargeTotal(old.units) != chargeTotal(transaction.units)
      } ?? true
    guard let pair else {
      if financialChange && !indices.isEmpty {
        throw ViewInputError(
          L10n.text("The imported conversion data matches the original currency."))
      }
      return
    }
    let previous = ForeignGrossDraft(original: original, pair: pair)
    let amount = WorkbenchFormat.trimmed(amount)
    let rate = WorkbenchFormat.trimmed(rate)
    let entered = amount != previous.amount || rate != previous.rate
    guard financialChange || entered else { return }
    guard indices.count <= 1 else {
      throw ViewInputError(
        L10n.text("The transaction contains multiple imported currency conversion entries."))
    }
    guard !amount.isEmpty, !rate.isEmpty else {
      throw ViewInputError(
        L10n.text("Enter the foreign currency gross amount and exchange rate from the statement."))
    }
    let foreignAmount =
      amount == previous.amount
      ? amount
      : try WorkbenchFormat.localizedDecimal(
        amount, label: L10n.text("Gross Amount in Foreign Currency"))
    let exchangeRate =
      rate == previous.rate
      ? rate
      : try WorkbenchFormat.localizedDecimal(
        rate, label: L10n.text("Exchange rate"), fractionDigits: 12)
    let unit = try buildGrossValueUnit(
      transaction: transaction, forexAmount: foreignAmount, forexCurrency: pair.base,
      exchangeRate: exchangeRate)
    if let index = indices.first {
      let existing = transaction.units[index]
      if existing.currency == unit.currency, existing.forexCurrency == unit.forexCurrency,
        WorkbenchFormat.decimal(existing.amount) == WorkbenchFormat.decimal(unit.amount),
        WorkbenchFormat.decimal(existing.forexAmount) == WorkbenchFormat.decimal(unit.forexAmount),
        WorkbenchFormat.decimal(existing.exchangeRate) == WorkbenchFormat.decimal(unit.exchangeRate)
      {
        return
      }
      transaction.units[index] = unit
    } else {
      transaction.units.append(unit)
    }
  }

  private func chargeTotal(_ units: [TransactionUnit]) -> Decimal {
    units.filter { $0.type == "FEE" || $0.type == "TAX" }
      .compactMap { WorkbenchFormat.decimal($0.amount) }.reduce(0, +)
  }
}
