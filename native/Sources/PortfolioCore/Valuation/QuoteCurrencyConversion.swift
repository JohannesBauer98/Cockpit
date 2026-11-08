import Foundation

public enum QuoteCurrencyConversionError: Error, LocalizedError {
  case missingRate, invalidQuote
  public var errorDescription: String? {
    switch self {
    case .missingRate: "An exchange rate is missing for an existing quote date. Update exchange rates and retry."
    case .invalidQuote: "The quote contains an invalid date or value. Review the quote history."
    }
  }
}

/// Converts a reviewed source series once, using the same dated FX path and
/// HALF_DOWN precision as benchmark valuation. This does not change any ledger entry.
public func convertingSecurityQuotes(
  _ security: Security, to currency: String, rates: [ExchangeRate]
) throws -> Security {
  let book = try RateBook(rates)
  func value(_ text: String, on date: String, allowZero: Bool = false) throws -> String {
    guard validDay(date), let amount = try? decimal(text),
      amount > 0 || (allowZero && amount == 0)
    else { throw QuoteCurrencyConversionError.invalidQuote }
    guard let rate = book.rate(security.currency, currency, date) else {
      throw QuoteCurrencyConversionError.missingRate
    }
    let result = halfDown(amount * rate, scale: 8)
    guard !result.isNaN, result >= 0, (allowZero || result > 0),
      result * 100_000_000 <= Decimal(Int64.max)
    else { throw QuoteCurrencyConversionError.invalidQuote }
    return decimalString(result)
  }
  var result = security
  result.prices = try security.prices.map {
    Price(date: $0.date, value: try value($0.value, on: $0.date))
  }
  if let latest = security.latest {
    result.latest = Price(date: latest.date, value: try value(latest.value, on: latest.date))
    if var details = security.latestDetails {
      details.high = try details.high.map { try value($0, on: latest.date, allowZero: true) }
      details.low = try details.low.map { try value($0, on: latest.date, allowZero: true) }
      result.latestDetails = details
    }
  }
  result.currency = currency
  return result
}
