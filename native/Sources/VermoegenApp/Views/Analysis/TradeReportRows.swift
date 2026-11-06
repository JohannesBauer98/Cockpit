import Foundation
import PortfolioCore

enum TradeStatusFilter: String, CaseIterable, Identifiable {
  case all = "Alle"
  case open = "Offen"
  case closed = "Geschlossen"
  var id: Self { self }
}

enum TradeOutcomeFilter: String, CaseIterable, Identifiable {
  case all = "Alle Ergebnisse"
  case profit = "Mit Gewinn"
  case loss = "Mit Verlust"
  var id: Self { self }
}

struct TradeReportRow: Identifiable {
  let id: String
  let securityId: String
  let portfolioId: String
  let isLong: Bool
  let start: String
  let end: String?
  let shares: String
  let currency: String
  let entry: String?
  let currentOrExit: String?
  let profitLoss: String?
  let returnPercent: Double?
  let irr: Double?
  let holdingDays: Int

  static func rows(_ collection: TradeCollection) -> [Self] {
    let open = collection.openTrades.enumerated().map { index, trade in
      Self(
        id: "open/\(index)", securityId: trade.securityId, portfolioId: trade.portfolioId,
        isLong: trade.isLong, start: trade.start, end: nil, shares: trade.shares,
        currency: trade.currency, entry: trade.entryValue, currentOrExit: trade.marketValue,
        profitLoss: trade.profitLoss, returnPercent: trade.returnPercent, irr: trade.irr,
        holdingDays: trade.holdingDays)
    }.sorted { $0.start > $1.start }
    let closed = collection.trades.enumerated().map { index, trade in
      Self(
        id: "closed/\(index)", securityId: trade.securityId, portfolioId: trade.portfolioId,
        isLong: trade.isLong, start: trade.start, end: trade.end, shares: trade.shares,
        currency: trade.currency, entry: trade.entryValue, currentOrExit: trade.exitValue,
        profitLoss: trade.profitLoss, returnPercent: trade.returnPercent, irr: trade.irr,
        holdingDays: trade.holdingDays)
    }.sorted { ($0.end ?? "") > ($1.end ?? "") }
    return open + closed
  }

  func matches(
    _ status: TradeStatusFilter, _ outcome: TradeOutcomeFilter, search: String,
    names: [String: String]
  ) -> Bool {
    if (status == .open && end != nil) || (status == .closed && end == nil) { return false }
    if !search.isEmpty
      && names[securityId]?.localizedStandardContains(search) != true
      && names[portfolioId]?.localizedStandardContains(search) != true
    {
      return false
    }
    switch outcome {
    case .all: return true
    case .profit: return WorkbenchFormat.decimal(profitLoss).map { $0 > 0 } == true
    case .loss: return WorkbenchFormat.decimal(profitLoss).map { $0 < 0 } == true
    }
  }
}
