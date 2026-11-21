import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum TradeStatusFilter: String, CaseIterable, Identifiable {
  case all = "Alle"
  case open = "Offen"
  case closed = "Geschlossen"
  package var id: Self { self }
}

package enum TradeOutcomeFilter: String, CaseIterable, Identifiable {
  case all = "Alle Ergebnisse"
  case profit = "Mit Gewinn"
  case loss = "Mit Verlust"
  package var id: Self { self }
}

package struct TradeReportRow: Identifiable, Hashable, Sendable {
  package let id: String
  package let securityId: String
  package let portfolioId: String
  package let isLong: Bool
  package let start: String
  package let end: String?
  package let shares: String
  package let currency: String
  package let entry: String?
  package let currentOrExit: String?
  package let profitLoss: String?
  package let returnPercent: Double?
  package let irr: Double?
  package let holdingDays: Int
  package let transactionIDs: [String]

  package var statusTitle: String {
    end == nil ? L10n.text("Open", key: "trade.open") : L10n.legacyText(TradeStatusFilter.closed.rawValue)
  }

  package var valueTitle: String {
    end == nil ? L10n.text("Current value") : L10n.text("Exit value")
  }

  package var resultText: String {
    let sign = (WorkbenchFormat.decimal(profitLoss) ?? 0) > 0 ? "+" : ""
    return sign + WorkbenchFormat.money(profitLoss, currency)
  }

  package func originalTransactions(in document: PortfolioDocument) -> [PortfolioCore.Transaction] {
    let ids = Set(transactionIDs)
    return document.transactions.filter { ids.contains($0.id) }.sorted {
      $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date
    }
  }

  package static func rows(_ collection: TradeCollection) -> [Self] {
    let open = collection.openTrades.enumerated().map { index, trade in
      Self(
        id: "open/\(index)", securityId: trade.securityId, portfolioId: trade.portfolioId,
        isLong: trade.isLong, start: trade.start, end: nil, shares: trade.shares,
        currency: trade.currency, entry: trade.entryValue, currentOrExit: trade.marketValue,
        profitLoss: trade.profitLoss, returnPercent: trade.returnPercent, irr: trade.irr,
        holdingDays: trade.holdingDays, transactionIDs: trade.transactionIds)
    }.sorted { $0.start > $1.start }
    let closed = collection.trades.enumerated().map { index, trade in
      Self(
        id: "closed/\(index)", securityId: trade.securityId, portfolioId: trade.portfolioId,
        isLong: trade.isLong, start: trade.start, end: trade.end, shares: trade.shares,
        currency: trade.currency, entry: trade.entryValue, currentOrExit: trade.exitValue,
        profitLoss: trade.profitLoss, returnPercent: trade.returnPercent, irr: trade.irr,
        holdingDays: trade.holdingDays, transactionIDs: trade.transactionIds)
    }.sorted { ($0.end ?? "") > ($1.end ?? "") }
    return open + closed
  }

  package func matches(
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

  package init(
    id: String, securityId: String, portfolioId: String, isLong: Bool, start: String,
    end: String? = nil, shares: String, currency: String, entry: String? = nil,
    currentOrExit: String? = nil, profitLoss: String? = nil, returnPercent: Double? = nil,
    irr: Double? = nil, holdingDays: Int, transactionIDs: [String] = []
  ) {
    self.id = id
    self.securityId = securityId
    self.portfolioId = portfolioId
    self.isLong = isLong
    self.start = start
    self.end = end
    self.shares = shares
    self.currency = currency
    self.entry = entry
    self.currentOrExit = currentOrExit
    self.profitLoss = profitLoss
    self.returnPercent = returnPercent
    self.irr = irr
    self.holdingDays = holdingDays
    self.transactionIDs = transactionIDs
  }
}
