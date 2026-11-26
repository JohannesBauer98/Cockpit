import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateRecord: Identifiable {
  let owner: RealEstateProperty
  let entry: RealEstateEntry
  var id: UUID { entry.id }
  var relation: RealEstateEntry? { owner.entries.first { $0.id == entry.relatedID } }
  func reference(_ key: String) -> RealEstateEntry? {
    guard let raw = entry.values[key], let id = UUID(uuidString: raw) else { return nil }
    return owner.entries.first { $0.id == id }
  }
}

struct EstateRecordsPage: View {
  let section: RealEstateSection
  let properties: [RealEstateProperty]
  let document: PortfolioDocument
  let date: Date
  @Binding var objectID: UUID?
  let open: (EstateRecord) -> Void
  let add: (RealEstateKind, RealEstateProperty, UUID?) -> Void
  let moveOut: (EstateRecord) -> Void
  let remove: (EstateRecord) -> Void
  let openFile: (String) -> Void
  let switchPage: (RealEstateSection) -> Void
  let activateUnit: (EstateRecord) -> Void
  let confirmBalance: (EstateRecord) -> Void
  let confirmDrawdown: (EstateRecord) -> Void
  let createLease: (EstateRecord) -> Void
  let chooseDebtSource: (EstateRecord) -> Void
  let savePlanning: (RealEstateProperty) -> Void
  var planningPreview: RealEstatePlanningPreview? = nil

  @State var search = ""
  @State var kind: RealEstateKind?
  @State var status: String?
  @State var period: ReportPeriod = .month
  @State var range: ClosedRange<Date>?
  @State var yearly = false
  @Binding var planningTab: RealEstatePlanningTab
  var comparePlan: Bool { planningTab == .comparison }
  @State var selectedID: UUID?
  @Environment(\.hidesFinancialValues) var hidden

  var day: String { WorkbenchFormat.iso(date) }
  var month: String { String(day.prefix(7)) }
  var start: String {
    if period == .month { return month + "-01" }
    if period == .yearToDate { return String(day.prefix(4)) + "-01-01" }
    let value = period == .custom ? range?.lowerBound : period.startDate(ending: date)
    return value.map { WorkbenchFormat.iso($0) } ?? "0001-01-01"
  }
  var end: String { period == .custom ? range.map { WorkbenchFormat.iso($0.upperBound) } ?? day : day }
  var monthOfReport: String { String(end.prefix(7)) }
  var scoped: [RealEstateProperty] { properties.filter { objectID == nil || $0.id == objectID } }

  var records: [EstateRecord] {
    let kinds = section == .cashFlow ? RealEstateKind.allCases.filter(\.isCashFlow) : section.kinds
    let transactionNames = Dictionary(document.transactions.map { ($0.id, $0.ownerId) }, uniquingKeysWith: { first, _ in first })
    let accountNames = Dictionary(document.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let query = WorkbenchFormat.trimmed(search)
    return scoped.flatMap { property in
      property.entries.compactMap { entry -> EstateRecord? in
        guard kinds.contains(entry.kind), kind == nil || kind == entry.kind else { return nil }
        let row = EstateRecord(owner: property, entry: entry)
        guard status == nil || status == statusKey(row) || status == category(row) else { return nil }
        if section == .journal || section == .cashFlow || section == .values {
          guard (start...end).contains(entry.day) else { return nil }
        }
        if !query.isEmpty {
          let name = hidden && entry.kind == .document ? nil : entry.name
          let core = [property.name, name, entry.kind.title, row.relation?.name, category(row)]
          let details = hidden ? [] : [entry.values["note"], entry.values["source"], fileTitle(entry),
            entry.transactionID.flatMap { transactionNames[$0] }.flatMap { accountNames[$0] }]
          guard (core + details).compactMap({ $0 }).contains(where: { $0.localizedCaseInsensitiveContains(query) })
          else { return nil }
        }
        return row
      }
    }.sorted {
      if section == .construction { return ($0.entry.day, $0.entry.name) < ($1.entry.day, $1.entry.name) }
      return ($0.entry.day, $0.entry.name) > ($1.entry.day, $1.entry.name)
    }
  }

  var body: some View {
    let rows = records
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if section != .planning || scoped.count != 1 || scoped.first?.usesNativePlanning != true {
        filters
      }
      if section == .units { unitsControl }
      if section == .cashFlow {
        cashFlow(rows, showsTable: true)
      } else if section == .journal {
        table(rows)
        cashFlow(rows, showsTable: false)
      } else if section == .documents {
        documentSection(rows)
      } else if section == .planning, scoped.count == 1, let property = scoped.first, property.usesNativePlanning {
        EstateNativePlanning(property: property.withNativePlanningInputs, properties: properties,
          document: document, day: day, open: open, add: add, switchPage: switchPage, save: savePlanning,
          objectID: $objectID, tab: $planningTab, preview: planningPreview)
          .id(property.id)
      } else if section == .planning, scoped.contains(where: \.usesNativePlanning) {
        reportPanel(L10n.text("Property planning")) {
          Text(L10n.text("Choose a property to view its forecast.")).foregroundStyle(.secondary)
          ForEach(scoped) { property in Button(property.name) { objectID = property.id } }
        }
      } else {
        switch section {
        case .units: unitsReport(rows)
        case .rental: rentalReport(rows)
        case .financing: financingReport(rows)
        case .construction: constructionReport(rows)
        case .values: valuationsReport(rows)
        case .planning: planningReport(rows)
        default: EmptyView()
        }
        if section == .planning && !comparePlan {
          let forecasts = rows.filter { $0.entry.kind == .annualPlan }
          let assumptions = rows.filter { $0.entry.kind != .annualPlan }
          if !forecasts.isEmpty || assumptions.isEmpty {
            table(forecasts, forecast: true)
          }
          if !assumptions.isEmpty { table(assumptions) }
        } else if section == .rental {
          let leases = rows.filter { $0.entry.kind == .lease }
          let other = rows.filter { $0.entry.kind != .lease }
          if !leases.isEmpty || other.isEmpty { table(leases, lease: true) }
          if !other.isEmpty { table(other) }
        } else if section != .planning {
          table(rows)
        }
        if section == .planning, let selected = scoped.first, scoped.count == 1,
          let sheets = selected.sourceSheets {
          DisclosureGroup(L10n.text("Workbook source")) {
            EstateWorkbookSource(sheets: sheets, source: selected.sourceName ?? "")
          }
        }
      }
    }
    .onChange(of: hidden) { _, hidden in if hidden { search = "" } }
    .onChange(of: rows.map(\.id)) { _, ids in
      if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
    }
    .onChange(of: objectID) { _, _ in status = nil }
  }

  private var filters: some View {
    let onReset: (() -> Void)? = hasFilters ? { reset() } : nil
    return EstateFilterPanel(searchLabel: searchLabel, search: $search, reset: onReset) {
      propertyFilter
      if section.kinds.count > 1 && section != .units { kindFilter }
      if !statusChoices.isEmpty { statusFilter }
      if showsPeriod { periodControl }
      if section == .cashFlow {
        Picker(L10n.text("Grouping"), selection: $yearly) {
          Text(L10n.text("Month")).tag(false)
          Text(L10n.text("Year")).tag(true)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
      }
    }
  }

  private var propertyFilter: some View {
    let values: [UUID?] = [nil] + properties.map { $0.id }
    return EstateChoice<UUID?>(title: L10n.text("Property"), symbol: "house",
      selection: $objectID, values: values) { value in
        properties.first { $0.id == value }?.name ?? L10n.text("All properties")
      }
  }

  private var kindFilter: some View {
    let values: [RealEstateKind?] = [nil] + section.kinds.map { Optional($0) }
    let title = section == .journal ? L10n.text("All transaction types") : L10n.text("All record types")
    return EstateChoice<RealEstateKind?>(title: L10n.text("Type"), symbol: "line.3.horizontal.decrease",
      selection: $kind, values: values) { $0?.title ?? title }
  }

  private var statusFilter: some View {
    let values: [String?] = [nil] + statusChoices.map { Optional($0) }
    return EstateChoice<String?>(title: L10n.text("Status"), symbol: "line.3.horizontal.decrease",
      selection: $status, values: values) { $0.map(statusLabel) ?? L10n.text("All statuses") }
  }

  private var showsPeriod: Bool {
    [.journal, .rental, .values, .cashFlow].contains(section)
  }

  private var unitsControl: some View {
    Picker(L10n.text("Type"), selection: Binding(get: { kind == .maintenance ? true : false }, set: {
      kind = $0 ? .maintenance : .unit
      status = nil
    })) {
      Text(L10n.text("Units")).tag(false)
      Text(L10n.text("Maintenance")).tag(true)
    }.labelsHidden().pickerStyle(.segmented).fixedSize()
    .onAppear { if kind == nil { kind = .unit } }
  }

  private var periodControl: some View {
    ChartPeriodControl(periods: section == .rental ? [.month, .custom] : [.month, .yearToDate, .year, .all, .custom],
      period: $period, dates: range ?? (date...date), applyDates: { range = $0 }) { current in
        SelectionFieldLabel(title: current == .month ? L10n.text("Current month") : current.title, symbol: "calendar")
      }
  }

  private var hasFilters: Bool {
    objectID != nil || status != nil || (section != .units && kind != nil) || !search.isEmpty || period != .month
  }

  private func reset() {
    objectID = nil
    status = nil
    kind = section == .units ? .unit : nil
    search = ""
    period = .month
    range = nil
  }

  private var searchLabel: String {
    switch section {
    case .journal: L10n.text("Search transactions …")
    case .rental: L10n.text("Search leases…")
    case .documents: L10n.text("Search documents…")
    default: L10n.text("Search property records…")
    }
  }

  private var statusChoices: [String] {
    switch section {
    case .units: return kind == .maintenance ? ["scheduled", "ordered", "completed"] :
      ["rented", "vacant", "owner", "planned", "upcoming", "unknown"]
    case .rental: return ["active", "upcoming", "ended", "planned"]
    case .construction: return ["planned", "confirmed"]
    case .financing: return ["active", "undrawn", "settled", "planned"]
    case .values, .documents:
      return Set(scoped.flatMap(\.entries).filter { section.kinds.contains($0.kind) }
        .compactMap { section == .values ? $0.values["source"] : $0.values["category"] })
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    default: return []
    }
  }

  func statusLabel(_ key: String) -> String {
    switch key {
    case "active": L10n.text("Active")
    case "ended": L10n.text("Ended")
    case "planned": L10n.text("Planned")
    case "upcoming": L10n.text("Upcoming start")
    case "confirmed": L10n.text("Confirmed")
    case "settled": L10n.text("Paid off")
    case "undrawn": L10n.text("No drawdown recorded")
    case "rented": L10n.text("Rented")
    case "vacant": L10n.text("Vacancy")
    case "owner": L10n.text("Owner use")
    case "scheduled": L10n.text("Planned")
    case "ordered": L10n.text("Commissioned")
    case "completed": L10n.text("Completed")
    case "unknown": L10n.text("Unknown")
    default: key
    }
  }

  private func statusKey(_ row: EstateRecord) -> String {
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

  private func category(_ row: EstateRecord) -> String? {
    row.entry.values[section == .values ? "source" : "category"]
  }

  private func table(_ rows: [EstateRecord], forecast: Bool = false, lease: Bool = false) -> some View {
    let schema = columns(forecast: forecast, lease: lease)
    let title = forecast ? L10n.text("Annual forecast") : lease ? L10n.text("Leases") : tableTitle
    return EstateTable(title: title, headers: schema.titles,
      rows: rows.map { tableRow($0, forecast: forecast, lease: lease) },
      financialColumns: schema.amounts, selection: $selectedID, open: { id in
        if let row = rows.first(where: { $0.id == id }) { open(row) }
      }, actions: { id in
        guard let row = rows.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
        return AnyView(rowActions(row))
      })
  }

  private var tableTitle: String {
    switch section {
    case .units: kind == .maintenance ? L10n.text("Maintenance") : L10n.text("Units")
    case .journal: L10n.text("Property journal")
    case .rental: L10n.text("Leases and records")
    case .financing: L10n.text("Loan register")
    case .construction: L10n.text("Milestones and drawdowns")
    case .values: L10n.text("Valuation history")
    case .planning: L10n.text("Planning records")
    default: L10n.text("Records")
    }
  }

  private func columns(forecast: Bool, lease: Bool) -> (titles: [String], amounts: Set<Int>) {
    let object = L10n.text("Property")
    let status = L10n.text("Status")
    let name = L10n.text("Name")
    let date = L10n.text("Date")
    let amount = L10n.text("Amount")
    let type = L10n.text("Type")
    switch section {
    case .units where kind != .maintenance:
      return ([name, object, type, L10n.text("Area (m²)"), status, L10n.text("Rooms")], [3, 5])
    case .units:
      return ([name, object, L10n.text("Due date"), status, L10n.text("Budget"), L10n.text("Paid")], [4, 5])
    case .journal:
      return ([date, L10n.text("Transaction type"), object, L10n.text("Account"), L10n.text("Assignment"), amount], [5])
    case .rental where lease:
      return ([name, object, L10n.text("Start date"), L10n.text("Base rent"), L10n.text("Utilities"), status], [3, 4])
    case .financing:
      return ([name, object, status, L10n.text("Interest rate (%)"), amount, L10n.text("Outstanding debt")], [3, 4, 5])
    case .construction:
      return ([name, object, L10n.text("Due date"), L10n.text("Share of disbursement (%)"), amount, status], [3, 4])
    case .values:
      return ([date, object, L10n.text("Source"), L10n.text("Ownership (%)"), L10n.text("Property value"), status], [3, 4])
    case .planning where forecast:
      return ([name, object, date, L10n.text("Expected rent"), L10n.text("Expected loan balance"), L10n.text("Net cash flow")], [3, 4, 5])
    default:
      return ([name, object, type, date, status, amount], [5])
    }
  }

  private func tableRow(_ row: EstateRecord, forecast: Bool, lease: Bool) -> EstateTableRow {
    let entry = row.entry
    let dateCell = EstateCell(text: WorkbenchFormat.dayLabel(entry.day), sortKey: entry.day)
    let name = EstateCell(text: entry.name, label: entry.kind.title)
    let owner = EstateCell(text: row.owner.name, label: row.relation?.name)
    let value = EstateCell.money(entry.cashAmount ?? entry.number("amount"), currency: row.owner.currency)
    let tag = statusKey(row)
    let stateText = tag == "upcoming" ? L10n.text("Starts on %@", WorkbenchFormat.dayLabel(entry.day)) : statusLabel(tag)
    let state = EstateCell(text: stateText,
      pill: ["active", "rented", "confirmed", "completed"].contains(tag), sortKey: tag == "upcoming" ? entry.day : nil)
    let cells: [EstateCell]
    switch section {
    case .units where kind != .maintenance:
      cells = [name, owner, .init(text: entry.values["category"] ?? "—"), numberCell(entry, "area"), state, numberCell(entry, "rooms")]
    case .units:
      cells = [name, owner, dateCell, state, value,
        .money(row.reference("expenseID")?.number("amount"), currency: row.owner.currency)]
    case .journal:
      let tx = document.transactions.first { $0.id == entry.transactionID }
      let account = tx.flatMap { t in document.accounts.first { $0.id == t.ownerId }?.name }
      let link = entry.planned ? L10n.text("Planned") : entry.transactionID == nil ? L10n.text("Property only")
        : entry.hasCurrentLink(in: document, currency: row.owner.currency) ? L10n.text("Assigned") : L10n.text("Review payment link")
      cells = [dateCell, .init(text: entry.kind.title, label: entry.name), owner, .init(text: account ?? "—"),
        .init(text: link, pill: account != nil && !entry.planned), value]
    case .rental where lease:
      cells = [name, owner, dateCell, .money(entry.number("amount"), currency: row.owner.currency),
        .money(entry.number("utilities"), currency: row.owner.currency), state]
    case .financing:
      let balance = row.owner.balance(for: entry, at: day, in: document)
      let balanceHint = entry.kind == .loan && balance == nil ? L10n.text("Confirmed balance pending") : nil
      cells = [name, owner, state, numberCell(entry, "rate"), value,
        .money(balance, currency: row.owner.currency, label: balanceHint)]
    case .construction:
      let conflict = entry.kind == .milestone && entry.planned
        && (row.owner.plannedConstructionEnd.map { entry.day > $0 } ?? false)
      cells = [name, owner, dateCell, numberCell(entry, "rate"), value,
        conflict ? .init(text: L10n.text("Review date"), pill: false) : state]
    case .values:
      cells = [dateCell, owner, .init(text: entry.values["source"] ?? entry.name),
        .init(text: WorkbenchFormat.number(row.owner.sharePercent) + " %", rawAmount: row.owner.sharePercent, sensitive: true),
        .money(entry.number("amount").map { $0 * row.owner.fraction }, currency: row.owner.currency), state]
    case .planning where forecast:
      let choice = EstateWorkbookDebtChoice.archived(for: entry, in: row.owner)
      let balance = choice?.source(for: entry) == .unresolved ? nil : entry.number("balance")
      cells = [name, owner, dateCell, .money(entry.number("rent"), currency: row.owner.currency),
        .money(balance, currency: row.owner.currency, label: choice?.label(for: entry)),
        .money(entry.number("amount"), currency: row.owner.currency, label: cashFlowLabel(row))]
    default: cells = [name, owner, .init(text: entry.kind.title), dateCell, state, value]
    }
    return EstateTableRow(id: row.id, cells: cells)
  }

  func numberCell(_ entry: RealEstateEntry, _ key: String) -> EstateCell {
    EstateCell(text: WorkbenchFormat.number(entry.values[key]), rawAmount: entry.values[key], sensitive: true)
  }

  func fileTitle(_ entry: RealEstateEntry) -> String? {
    entry.values["file"].map { URL(fileURLWithPath: $0).lastPathComponent }
  }

  func rowActions(_ row: EstateRecord) -> some View {
    Menu {
      Button(L10n.text("Edit")) { open(row) }
      if EstateWorkbookDebtChoice.archived(for: row.entry, in: row.owner) != nil {
        Button(L10n.text("Choose balance source…")) { chooseDebtSource(row) }
      }
      if let path = row.entry.values["file"] {
        Button(L10n.text("Open File")) { openFile(path) }
      }
      if row.entry.kind == .lease {
        Button(L10n.text("Record rent payment")) { add(.rent, row.owner, row.id) }
        Button(L10n.text("Change rent")) { add(.rentChange, row.owner, row.id) }
        Button(L10n.text("Record move-out")) { moveOut(row) }.disabled(row.entry.planned)
      }
      if row.entry.kind == .unit && row.entry.planned {
        Button(L10n.text("Activate unit")) { activateUnit(row) }
      }
      if row.entry.kind == .draw && row.entry.planned {
        Button(L10n.text("Confirm disbursement")) { confirmDrawdown(row) }
      }
      if row.entry.kind == .loan {
        Button(L10n.text(row.entry.planned ? "Confirm loan and balance" : "Confirmed loan balance")) {
          confirmBalance(row)
        }
        Button(L10n.text("Loan payment")) { add(.payment, row.owner, row.id) }.disabled(row.entry.planned)
      }
      Button(L10n.text("Remove"), role: .destructive) { remove(row) }
    } label: {
      Image(systemName: "ellipsis.circle")
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel(L10n.text("Actions")).disabled(hidden)
  }
}
