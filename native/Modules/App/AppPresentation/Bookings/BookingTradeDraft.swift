import AppContracts
import Foundation
import PortfolioCore

package struct BookingTradeDraft {
  package var quote = ""
  package var calculatesFromQuote = true

  package init(quote: String = "", calculatesFromQuote: Bool = true) {
    self.quote = quote
    self.calculatesFromQuote = calculatesFromQuote
  }

  package func calculate(type: String, shares: String, fees: String, taxes: String, rate: String?) throws
    -> TradeCalculation
  {
    guard !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ViewInputError(L10n.text("Enter a price or switch to the statement amount."))
    }
    let shares = try WorkbenchFormat.localizedDecimal(shares, label: L10n.text("Shares"))
    let quote = try WorkbenchFormat.localizedDecimal(quote, label: L10n.text("Price"))
    let fee = try WorkbenchFormat.localizedDecimal(
      fees.isEmpty ? "0" : fees, label: L10n.text("Fees"), fractionDigits: 2)
    let tax = try WorkbenchFormat.localizedDecimal(
      taxes.isEmpty ? "0" : taxes, label: L10n.text("Taxes"), fractionDigits: 2)
    let rate =
      try rate.map {
        try WorkbenchFormat.localizedDecimal(
          $0, label: L10n.text("Exchange rate"), fractionDigits: 12)
      } ?? "1"
    do {
      return try TradeCalculation(
        type: type, shares: shares, quote: quote, fees: fee, taxes: tax, exchangeRate: rate)
    } catch TradeCalculationError.nonPositiveTotal {
      throw ViewInputError(
        L10n.text(
          "The gross value and settlement amount must be greater than zero. Check the price and charges."
        ))
    } catch {
      throw ViewInputError(
        L10n.text(
          "Enter valid shares, price, charges and exchange rate within the supported range."))
    }
  }

  package static func suggestedPrice(_ security: Security?, date: String) -> Price? {
    guard let security else { return nil }
    return (try? securityPricesIncludingLatest(security))?
      .filter { $0.date <= date }.max { $0.date < $1.date }
  }
}
