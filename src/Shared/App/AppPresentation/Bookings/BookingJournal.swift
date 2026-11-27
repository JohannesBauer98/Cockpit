import AppContracts
import Foundation
import PortfolioCore
import PortfolioIO

package enum BookingJournalScope: Hashable, Sendable {
  case all
  case owner(LedgerDetailTarget)
  case group(String)

  package var target: LedgerDetailTarget? {
    if case .owner(let target) = self { return target }
    return nil
  }

  package func exists(in document: PortfolioDocument) -> Bool {
    switch self {
    case .all: return true
    case .owner(let target): return target.resolve(in: document) != nil
    case .group(let id): return document.portfolioGroups?.contains { $0.id == id } == true
    }
  }
}

package enum BookingKindGroup: String, CaseIterable, Identifiable {
  case securities = "group:securities"
  case trades = "group:trades"
  case savings = "group:savings"
  case interest = "group:interest"
  case taxes = "group:taxes"
  case fees = "group:fees"
  case transfers = "group:transfers"
  case deliveries = "group:deliveries"

  package var id: String { rawValue }

  package var title: String {
    switch self {
    case .securities: L10n.text("Securities transactions")
    case .trades: L10n.text("Purchases and sales")
    case .savings: L10n.text("Deposits and withdrawals")
    case .interest: L10n.text("Interest and interest charges")
    case .taxes: L10n.text("With taxes")
    case .fees: L10n.text("With fees")
    case .transfers: L10n.text("Transfers")
    case .deliveries: L10n.text("Inbound and outbound deliveries")
    }
  }

  package func matches(_ row: Transaction) -> Bool {
    switch self {
    case .securities:
      row.ownerType == "portfolio" || ["BUY", "SELL", "DIVIDENDS"].contains(row.type)
    case .trades: ["BUY", "SELL"].contains(row.type)
    case .savings: ["DEPOSIT", "REMOVAL"].contains(row.type)
    case .interest: ["INTEREST", "INTEREST_CHARGE"].contains(row.type)
    case .taxes: ["TAXES", "TAX_REFUND"].contains(row.type) || hasPositiveUnit(row, type: "TAX")
    case .fees: ["FEES", "FEES_REFUND"].contains(row.type) || hasPositiveUnit(row, type: "FEE")
    case .transfers: ["TRANSFER_OUT", "TRANSFER_IN"].contains(row.type)
    case .deliveries: ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(row.type)
    }
  }

  private func hasPositiveUnit(_ row: Transaction, type: String) -> Bool {
    row.units.filter { $0.type == type }.compactMap { WorkbenchFormat.decimal($0.amount) }
      .reduce(Decimal.zero, +) > 0
  }
}

package func bookingCreationType(_ filter: String) -> String? {
  filter.isEmpty || BookingKindGroup(rawValue: filter) != nil ? nil : filter
}

package struct BookingJournal {
  private let document: PortfolioDocument
  private let names: LedgerOwnerNames
  private let securities: [String: Security]
  private let pairs: [String: [Transaction]]

  package init(_ document: PortfolioDocument) {
    self.document = document
    names = LedgerOwnerNames(document)
    securities = Dictionary(
      document.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    pairs = Dictionary(grouping: document.transactions.filter { $0.crossEntryId != nil }) {
      $0.crossEntryId ?? ""
    }
  }

  package func rows(
    scope: BookingJournalScope, kind: String = "", dates: ClosedRange<String>? = nil,
    search: String = "", includeFinancialDetails: Bool = true
  ) -> [Transaction] {
    let query = WorkbenchFormat.trimmed(search)
    let number = includeFinancialDetails ? BookingNumberPrefix(query) : nil
    let kindGroup = BookingKindGroup(rawValue: kind)
    let members: Set<LedgerDetailTarget>?
    if case .group(let id) = scope {
      guard let group = document.portfolioGroups?.first(where: { $0.id == id }) else { return [] }
      members = Set(
        group.accountIds.map(LedgerDetailTarget.account)
          + group.portfolioIds.map(LedgerDetailTarget.portfolio))
    } else {
      members = nil
    }

    return document.transactions.filter { row in
      let counterpart = peer(of: row)
      let owner = LedgerDetailTarget(row)
      if let target = scope.target {
        guard owner == target else { return false }
      } else {
        if counterpart != nil && isSecondaryLeg(row, peer: counterpart) { return false }
        if let members, owner.map(members.contains) != true,
          counterpart.flatMap(LedgerDetailTarget.init).map(members.contains) != true
        {
          return false
        }
      }
      if !kind.isEmpty && (kindGroup?.matches(row) ?? (row.type == kind)) == false { return false }
      if let dates, !dates.contains(String(row.date.prefix(10))) { return false }
      if query.isEmpty { return true }
      let security = row.securityId.flatMap { securities[$0] }
      let fields = [
        security?.name, security?.isin, security?.wkn, security?.ticker, names[row],
        counterpart.flatMap { names[$0] }, includeFinancialDetails ? row.note : nil,
        bookingLabel(row.type), row.type,
      ]
      return fields.compactMap { $0 }.contains { $0.localizedStandardContains(query) }
        || number?.matches(row.amount) == true || number?.matches(row.shares) == true
    }
  }

  package func counterpartNames(for rows: [Transaction]) -> [String: String] {
    rows.reduce(into: [:]) { namesByRow, row in
      namesByRow[row.id] = peer(of: row).flatMap { names[$0] }
    }
  }

  package func recentRows(scope: BookingJournalScope) -> [Transaction] {
    Array(rows(scope: scope).reversed().sorted { $0.date > $1.date }.prefix(4))
  }

  package func affectedRows(deleting ids: Set<String>) -> [Transaction] {
    let crossIds = Set(
      document.transactions.filter { ids.contains($0.id) }.compactMap(\.crossEntryId))
    return document.transactions.filter {
      ids.contains($0.id) || $0.crossEntryId.map(crossIds.contains) == true
    }
  }

  package func peer(of row: Transaction) -> Transaction? {
    row.crossEntryId.flatMap { pairs[$0]?.first(where: { $0.id != row.id }) }
  }

  private func isSecondaryLeg(_ row: Transaction, peer: Transaction?) -> Bool {
    if row.type == "TRANSFER_IN" { return peer?.type == "TRANSFER_OUT" }
    return row.ownerType == "account" && ["BUY", "SELL"].contains(row.type)
      && peer?.ownerType == "portfolio" && peer?.type == row.type
  }
}

package func visibleBookingSelection(_ ids: Set<String>, rows: [Transaction]) -> [Transaction] {
  rows.filter { ids.contains($0.id) }
}

package func exportBookingRows(_ rows: [Transaction], document: PortfolioDocument) -> String {
  var snapshot = document
  snapshot.transactions = rows
  return exportCSV(snapshot)
}

package struct BookingNumberPrefix {
  package let whole: String
  package let fraction: String?

  package init?(_ text: String) {
    var clean = text.replacingOccurrences(of: ".", with: "")
    if clean.hasPrefix("-") { clean.removeFirst() }
    let parts = clean.split(separator: ",", omittingEmptySubsequences: false)
    let digits = parts.joined()
    guard (1...2).contains(parts.count), !digits.isEmpty,
      digits.allSatisfy({ $0 >= "0" && $0 <= "9" })
    else { return nil }
    whole = String(parts[0])
    fraction = parts.count == 2 ? String(parts[1]) : nil
  }

  package func matches(_ raw: String) -> Bool {
    guard let parsed = WorkbenchFormat.decimal(raw) else { return false }
    var value = abs(parsed)
    var rounded = Decimal.zero
    NSDecimalRound(&rounded, &value, 3, .bankers)
    let parts = NSDecimalNumber(decimal: rounded).stringValue.split(separator: ".")
    guard let first = parts.first, first.hasPrefix(whole) else { return false }
    guard let fraction else { return true }
    guard first == whole else { return false }
    if parts.count == 1 { return fraction.allSatisfy { $0 == "0" } }
    return parts[1].hasPrefix(fraction)
  }
}
