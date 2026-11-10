import AppContracts
import Foundation
import PortfolioCore

package enum PriceEditTarget: String, Sendable {
  case history
  case latest
}

package enum PriceEditError: LocalizedError {
  case changed
  case dateOccupied(Price)

  package var errorDescription: String? {
    switch self {
    case .changed: L10n.text("The quote has changed. Reopen the editor.")
    case .dateOccupied: L10n.text("A historical quote already exists for this date.")
    }
  }
}

package func applyManualPrice(
  _ replacement: Price?, original: Price?, target: PriceEditTarget,
  replacing confirmed: Price? = nil, originalDetails: LatestQuoteDetails? = nil,
  to security: inout Security
) throws {
  switch target {
  case .latest:
    guard security.latest == original, security.latestDetails == originalDetails else {
      throw PriceEditError.changed
    }
    security.latest = replacement
    if replacement == nil { security.latestDetails = nil }
  case .history:
    if let original {
      guard security.prices.filter({ $0.date == original.date }) == [original] else {
        throw PriceEditError.changed
      }
    }
    if let replacement, replacement.date != original?.date {
      let matching = security.prices.filter { $0.date == replacement.date }
      guard matching.count <= 1 else { throw PriceEditError.changed }
      let occupied = matching.first
      if let confirmed {
        guard occupied == confirmed else { throw PriceEditError.changed }
      } else if let occupied {
        throw PriceEditError.dateOccupied(occupied)
      }
    }
    security.prices.removeAll { $0.date == original?.date || $0.date == replacement?.date }
    if let replacement { security.prices.append(replacement) }
    security.prices.sort { $0.date < $1.date }
  }
}

package func manualPrice(amount: String, date: Date) throws -> Price {
  let amount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Quote"))
  guard (WorkbenchFormat.decimal(amount) ?? 0) > 0 else {
    throw ViewInputError(L10n.text("The quote must be greater than zero."))
  }
  return Price(date: WorkbenchFormat.iso(date), value: amount)
}
