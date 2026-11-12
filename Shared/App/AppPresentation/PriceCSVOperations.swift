import AppContracts
import PortfolioCore

package func mergedQuotes(_ security: Security) -> [Price] {
  var prices = Dictionary(
    security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, newest in newest })
  if let latest = security.latest { prices[latest.date] = latest }
  return prices.values.sorted { $0.date < $1.date }
}
