import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

struct EstateRecord: Identifiable, Sendable {
  let owner: RealEstateProperty
  let entry: RealEstateEntry
  var id: UUID { entry.id }
  var relation: RealEstateEntry? { owner.entries.first { $0.id == entry.relatedID } }
  var maintenanceDueDay: String { entry.values["until"] ?? entry.day }
  var maintenanceCompleted: Bool { entry.values["status"] == "completed" }

  func maintenanceOverdue(at day: String) -> Bool {
    !maintenanceCompleted && maintenanceDueDay < day
  }

  func needsPaymentLinkReview(in document: PortfolioDocument) -> Bool {
    !entry.planned && entry.transactionID != nil && !entry.hasCurrentLink(in: document, currency: owner.currency)
  }
  func reference(_ key: String) -> RealEstateEntry? {
    guard let raw = entry.values[key], let id = UUID(uuidString: raw) else { return nil }
    return owner.entries.first { $0.id == id }
  }
}

struct EstateRecordsResult: Sendable {
  let rows: [EstateRecord]
  let unitScopeRows: [EstateRecord]
  let installments: EstateConstructionInstallments?
  let constructionBookings: [String: EstateConstructionBookings]
}

struct EstateRecordsRequest: Hashable, Sendable {
  let report: EstateReportKey
  let section: RealEstateSection
  let end: String
  let kind: RealEstateKind?
  let status: String?
  let query: String
  let hidden: Bool
  var journalFilter: EstateJournalFilter = .all

  func result(properties: [RealEstateProperty], document: PortfolioDocument) throws -> EstateRecordsResult {
    let kinds = Set(section == .cashFlow
      ? RealEstateKind.allCases.filter { $0.isOperatingCashFlow || $0 == .draw || $0 == .reserve }
      : section.kinds)
    let searchesAccounts = !query.isEmpty && !hidden
    let accountNames = searchesAccounts ? Dictionary(document.accounts.map { ($0.id, $0.name) },
      uniquingKeysWith: { first, _ in first }) : [:]
    var transactionNames: [String: String] = [:]
    if searchesAccounts {
      let ids = Set(properties.flatMap { $0.entries.compactMap(\.transactionID) })
      if !ids.isEmpty {
        for (index, transaction) in document.transactions.enumerated() {
          if index.isMultiple(of: 256) { try Task.checkCancellation() }
          if ids.contains(transaction.id), transactionNames[transaction.id] == nil {
            transactionNames[transaction.id] = accountNames[transaction.ownerId]
          }
        }
      }
    }
    var rows: [EstateRecord] = []
    var unitScopeRows: [EstateRecord] = []
    for property in properties {
      for (index, entry) in property.entries.enumerated() {
        if index.isMultiple(of: 128) { try Task.checkCancellation() }
        guard kinds.contains(entry.kind), kind == nil || kind == entry.kind,
          journalFilter.includes(entry) else { continue }
        if let from = report.from, (entry.day < from || entry.day > end) { continue }
        let row = EstateRecord(owner: property, entry: entry)
        if section == .units { unitScopeRows.append(row) }
        let category = estateRecordCategory(row, section: section)
        guard status == nil || status == category || status == estateRecordStatus(row, at: report.day, document: document)
          || (status == "overdue" && entry.kind == .maintenance && row.maintenanceOverdue(at: report.day))
        else { continue }
        if !query.isEmpty {
          var publicFields = [property.name, entry.name, entry.kind.title, row.relation?.name, category]
          var details: [String?] = hidden ? [] : [entry.values["note"], entry.values["source"],
            entry.transactionID.flatMap { transactionNames[$0] }]
          if section == .values {
            publicFields += [entry.day, WorkbenchFormat.dayLabel(entry.day),
              estateValuationStage(property, at: report.day)]
            if valuationSource(entry) == nil { publicFields.append(L10n.text("No valuation source")) }
            if !hidden, let amount = entry.number("amount") { details.append(estateMoney(amount, property.currency)) }
          } else if entry.kind == .unit {
            publicFields += [entry.values["floor"], entry.values["category"]]
          }
          guard (publicFields + details).compactMap({ $0 }).contains(where: { $0.localizedCaseInsensitiveContains(query) })
          else { continue }
        }
        rows.append(row)
      }
    }
    try Task.checkCancellation()
    rows.sort {
      if section == .construction { return ($0.entry.day, $0.entry.name) < ($1.entry.day, $1.entry.name) }
      if section == .units, kind == .maintenance {
        return ($0.maintenanceCompleted ? 1 : 0, $0.maintenanceDueDay, $0.entry.name, $0.id.uuidString)
          < ($1.maintenanceCompleted ? 1 : 0, $1.maintenanceDueDay, $1.entry.name, $1.id.uuidString)
      }
      if section == .units, kind == .unit {
        let first = $0.entry.planned || $0.entry.day > report.day
        let second = $1.entry.planned || $1.entry.day > report.day
        return (first ? 1 : 0, $0.owner.name, $0.entry.name, $0.id.uuidString)
          < (second ? 1 : 0, $1.owner.name, $1.entry.name, $1.id.uuidString)
      }
      return ($0.entry.day, $0.entry.name) > ($1.entry.day, $1.entry.name)
    }
    let hasConstructionProject = section == .construction && properties.count == 1
    let installments = hasConstructionProject
      ? try EstateConstructionInstallments(milestones: rows.filter { $0.entry.kind == .milestone },
        through: report.day, in: document) : nil
    let bookings = hasConstructionProject
      ? try EstateConstructionBookings.byMonth(rows, through: report.day, in: document) : [:]
    return EstateRecordsResult(rows: rows, unitScopeRows: unitScopeRows,
      installments: installments, constructionBookings: bookings)
  }
}

func estateRecordStatus(_ row: EstateRecord, at day: String, document: PortfolioDocument) -> String {
  let entry = row.entry
  if entry.kind == .unit { return row.owner.unitUse(entry, at: day) }
  if entry.kind == .lease { return entry.effectiveStatus(at: day).rawValue }
  if entry.kind == .maintenance { return entry.values["status"] ?? "scheduled" }
  if entry.planned { return "planned" }
  if entry.kind == .loan {
    guard row.owner.balance(for: entry, at: day, in: document) == 0 else { return "active" }
    let hadPrincipal = row.owner.entries.contains { history in
      history.relatedID == entry.id && !history.planned && history.day <= day
        && (history.kind == .balance || history.kind.isDebtMovement) && (history.number("amount") ?? 0) > 0
    }
    return hadPrincipal ? "settled" : "undrawn"
  }
  return "confirmed"
}

func estateValuationStage(_ property: RealEstateProperty, at day: String) -> String {
  if property.isBeforeHandover(at: day) { return L10n.text("Construction phase") }
  if property.belongsToHoldings(at: day) { return L10n.text("In holdings") }
  return property.status.title
}

func valuationSource(_ entry: RealEstateEntry) -> String? {
  let source = WorkbenchFormat.trimmed(entry.values["source"] ?? "")
  return source.isEmpty ? nil : source
}

func estateRecordCategory(_ row: EstateRecord, section: RealEstateSection) -> String? {
  section == .values ? valuationSource(row.entry) : row.entry.values["category"]
}
