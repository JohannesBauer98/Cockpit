import Foundation

/// Ephemeral editor calculation. The ledger continues to store the settlement amount and units.
public struct TradeCalculation: Equatable, Sendable {
  public let gross: String
  public let convertedGross: String
  public let total: String

  public init(
    type: String, shares: String, quote: String, fees: String = "0", taxes: String = "0",
    exchangeRate: String = "1"
  ) throws {
    guard ["BUY", "SELL"].contains(type) else { throw TradeCalculationError.invalidInput }
    let shares = try decimal(shares)
    let quote = try decimal(quote)
    let fees = try decimal(fees)
    let taxes = try decimal(taxes)
    let rate = try decimal(exchangeRate)
    guard shares > 0, quote > 0, rate > 0, fees >= 0, taxes >= 0,
      rounded(shares, scale: 8) == shares, rounded(quote, scale: 8) == quote,
      rounded(fees) == fees, rounded(taxes) == taxes
    else { throw TradeCalculationError.invalidInput }
    // Match the PP 0.90.0 dialog's Math.round intermediates, including binary ties.
    // Inputs and results remain decimal strings; monetary intermediates are Int64 cents.
    guard shares * 100_000_000 <= Decimal(Int64.max) else { throw TradeCalculationError.outOfRange }
    let scaledShares = NSDecimalNumber(decimal: shares * 100_000_000).int64Value
    guard let binaryQuote = Double(decimalString(quote)),
      let binaryRate = Double(decimalString(rate)),
      let grossCents = Self.dialogCents(
        Double(scaledShares) * binaryQuote * 100 / 100_000_000),
      let convertedCents = Self.dialogCents(
        Double(grossCents) * binaryRate)
    else { throw TradeCalculationError.outOfRange }
    let gross = Decimal(grossCents) / 100
    let converted = Decimal(convertedCents) / 100
    let total = type == "BUY" ? converted + fees + taxes : converted - fees - taxes
    guard gross > 0, converted > 0, total > 0 else { throw TradeCalculationError.nonPositiveTotal }
    let limit = Decimal(Int64.max) / 100
    guard !gross.isNaN, !converted.isNaN, !total.isNaN,
      gross <= limit, converted <= limit, total <= limit
    else { throw TradeCalculationError.outOfRange }
    self.gross = decimalString(gross)
    self.convertedGross = decimalString(converted)
    self.total = decimalString(total)
  }

  private static func dialogCents(_ value: Double) -> Int64? {
    guard value.isFinite, value >= 0 else { return nil }
    return Int64(exactly: value.rounded(.toNearestOrAwayFromZero))
  }
}

public enum TradeCalculationError: Error, Equatable {
  case invalidInput, nonPositiveTotal, outOfRange
}
