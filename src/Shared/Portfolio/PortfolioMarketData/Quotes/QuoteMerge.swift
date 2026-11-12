import Foundation
import PortfolioCore

public struct QuoteHistoryBasisConflict: Error, Sendable {}

/// Merge an asynchronous download only where the source and existing prices
/// still equal the captured request. Concurrent manual edits take precedence.
public func mergeDownloadedQuotes(
  _ result: QuoteResult, snapshot: Security, into current: inout Security, today: String? = nil,
  missingCompletedDaysOnly: Bool = false
) throws {
  guard current.id == snapshot.id, current.ticker == snapshot.ticker,
    current.feed == snapshot.feed, current.feedUrl == snapshot.feedUrl,
    current.feedProperties == snapshot.feedProperties, current.currency == snapshot.currency
  else { throw MarketDataError.invalid("Die Kurskonfiguration wurde während des Abrufs geändert.") }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.dateFormat = "yyyy-MM-dd"
  let day = today ?? format.string(from: Date())
  if missingCompletedDaysOnly {
    var seen = Set(current.prices.map(\.date))
    let additions = result.prices.filter { $0.date < day && seen.insert($0.date).inserted }
    guard !additions.isEmpty else { return }
    guard current.prices == snapshot.prices else {
      throw MarketDataError.invalid(
        "Kurse wurden während des Abrufs bearbeitet. Deine Änderungen bleiben erhalten; bitte erneut abrufen.")
    }
    if let identity = result.historicalDataIdentity,
      identity != current.feedProperties?["HISTORICAL-DATA-IDENTITY"]
    {
      guard current.prices.isEmpty, result.warnings.isEmpty else { throw QuoteHistoryBasisConflict() }
      var properties = current.feedProperties ?? [:]
      properties["HISTORICAL-DATA-IDENTITY"] = identity
      current.feedProperties = properties
    }
    // A current-day provider response may still contain a provisional quote.
    // Keep every existing row; even a duplicate in a legacy import is untouched.
    current.prices = (current.prices + additions).sorted { $0.date < $1.date }
    return
  }
  let incoming = result.prices.filter { $0.date <= day }
  if let identity = result.historicalDataIdentity,
    identity != snapshot.feedProperties?["HISTORICAL-DATA-IDENTITY"]
  {
    guard !incoming.isEmpty, result.warnings.isEmpty else {
      throw MarketDataError.invalid(
        "Die neue Indexbasis enthält keine vollständige fehlerfreie Kursreihe.")
    }
    guard current.prices == snapshot.prices else {
      throw MarketDataError.invalid(
        "Die Kurshistorie wurde während des Abrufs bearbeitet. Bitte erneut aktualisieren.")
    }
    var replacement: [String: Price] = [:]
    for price in incoming where replacement[price.date] == nil { replacement[price.date] = price }
    current.prices = replacement.values.sorted { $0.date < $1.date }
    var properties = current.feedProperties ?? [:]
    properties["HISTORICAL-DATA-IDENTITY"] = identity
    current.feedProperties = properties
    return
  }
  var prices = Dictionary(current.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, new in new })
  let previous = Dictionary(
    snapshot.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, new in new })
  guard incoming.allSatisfy({ prices[$0.date] == previous[$0.date] }) else {
    throw MarketDataError.invalid(
      "Kurse wurden während des Abrufs bearbeitet. Deine Änderungen bleiben erhalten; bitte erneut abrufen."
    )
  }
  // PP Security.addAllPrices preserves older observations, but refreshes the
  // previous last historical date and fills zero-valued observations.
  let last = current.prices.map(\.date).max()
  for price in incoming {
    if prices[price.date] == nil || price.date == last
      || prices[price.date].flatMap({ Decimal(string: $0.value) }) == 0
    {
      prices[price.date] = price
    }
  }
  current.prices = prices.values.sorted { $0.date < $1.date }
}
