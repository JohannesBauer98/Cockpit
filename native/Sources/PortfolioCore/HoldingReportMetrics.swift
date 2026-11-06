import Foundation

/// Values for a holding in the overview's report currency. The cost basis is
/// the historical converted basis already calculated for that overview.
public struct HoldingReportMetrics: Sendable, Equatable {
  public var value: String?
  public var costBasis: String?
  public var gain: String?
  /// Percentage points; nil when either value is unavailable or the basis is zero.
  public var gainPercent: Double?
}

/// Uses the overview's valuation date and currency. PP returns a non-finite
/// percentage for a positive value with zero basis; this API represents it as nil.
public func holdingReportMetrics(
  _ holding: Holding, overview: Overview, fx: PortfolioFX
) throws -> HoldingReportMetrics {
  let converted: String?
  if let value = holding.value {
    converted = try fx.convert(value, from: holding.currency, to: overview.baseCurrency, date: overview.date)
  } else {
    converted = nil
  }
  let basis = holding.costBasisInReportCurrency
  guard let converted, let basis else {
    return HoldingReportMetrics(value: converted, costBasis: basis, gain: nil, gainPercent: nil)
  }
  let value = try decimal(converted)
  let cost = try decimal(basis)
  let gain = value - cost
  let percent = cost == 0 ? nil : asDouble(gain / cost * 100)
  return HoldingReportMetrics(value: converted, costBasis: basis, gain: decimalString(gain), gainPercent: percent)
}
