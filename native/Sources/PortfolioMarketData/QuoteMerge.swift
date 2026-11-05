import Foundation
import PortfolioCore

/// Merge an asynchronous download only where the source and existing prices
/// still equal the captured request. Concurrent manual edits take precedence.
public func mergeDownloadedQuotes(
  _ result: QuoteResult, snapshot: Security, into current: inout Security
) throws {
  guard current.id == snapshot.id, current.ticker == snapshot.ticker,
    current.feed == snapshot.feed, current.feedUrl == snapshot.feedUrl,
    current.feedProperties == snapshot.feedProperties, current.currency == snapshot.currency
  else { throw MarketDataError.invalid("Die Kurskonfiguration wurde während des Abrufs geändert.") }
  var prices = Dictionary(current.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, new in new })
  let previous = Dictionary(
    snapshot.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, new in new })
  guard result.prices.allSatisfy({ prices[$0.date] == previous[$0.date] }) else {
    throw MarketDataError.invalid(
      "Kurse wurden während des Abrufs bearbeitet. Deine Änderungen bleiben erhalten; bitte erneut abrufen."
    )
  }
  for price in result.prices { prices[price.date] = price }
  current.prices = prices.values.sorted { $0.date < $1.date }
}
