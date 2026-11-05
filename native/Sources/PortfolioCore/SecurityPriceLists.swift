import Foundation

public struct SecurityPricePair: Codable, Sendable, Equatable {
  public var latest: Price
  public var previous: Price
}

/// PP's price-list rule differs from valuation: historical prices win when
/// the latest quote shares a date with a historical quote.
public func securityPricesIncludingLatest(_ security: Security) throws -> [Price] {
  var prices = security.prices
  for price in prices where !validDay(price.date) {
    throw PortfolioCalculationError.invalidDate(price.date)
  }
  prices.sort { $0.date < $1.date }
  if let latest = security.latest {
    guard validDay(latest.date) else { throw PortfolioCalculationError.invalidDate(latest.date) }
    if !prices.contains(where: { $0.date == latest.date }) {
      prices.append(latest)
      prices.sort { $0.date < $1.date }
    }
  }
  return prices
}

/// The original latest-two calculation requires nonempty historical data,
/// excludes future dates, and returns nil unless two prices are available.
public func latestTwoSecurityPrices(_ security: Security, asOf date: String) throws
  -> SecurityPricePair?
{
  guard validDay(date) else { throw PortfolioCalculationError.invalidDate(date) }
  guard !security.prices.isEmpty else { return nil }
  let prices = try securityPricesIncludingLatest(security).filter { $0.date <= date }
  guard prices.count >= 2 else { return nil }
  return SecurityPricePair(latest: prices[prices.count - 1], previous: prices[prices.count - 2])
}
