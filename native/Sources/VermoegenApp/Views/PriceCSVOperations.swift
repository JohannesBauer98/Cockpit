import PortfolioCore

func mergedQuotes(_ security: Security) -> [Price] {
  var prices = Dictionary(
    security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, newest in newest })
  if let latest = security.latest { prices[latest.date] = latest }
  return prices.values.sorted { $0.date < $1.date }
}

func applyPriceCSV(_ imported: [Price], to security: inout Security) {
  var prices = Dictionary(
    security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, newest in newest })
  for price in imported { prices[price.date] = price }
  if let latest = security.latest,
    let replacement = imported.last(where: { $0.date == latest.date })
  {
    security.latest = replacement
  }
  security.prices = prices.values.sorted { $0.date < $1.date }
}
