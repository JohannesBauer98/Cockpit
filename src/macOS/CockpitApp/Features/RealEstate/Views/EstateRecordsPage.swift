import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateRecordsPage: View {
  let section: RealEstateSection
  let properties: [RealEstateProperty]
  let document: PortfolioDocument
  let stamp: DocumentStamp
  let date: Date
  @Binding var objectID: UUID?
  let open: (EstateRecord) -> Void
  let add: (RealEstateKind, RealEstateProperty, UUID?) -> Void
  let moveOut: (EstateRecord) -> Void
  let remove: (EstateRecord) -> Void
  let openFile: (String) -> Void
  let switchPage: (RealEstateSection) -> Void
  let activateUnit: (EstateRecord) -> Void
  let confirmLoan: (EstateRecord) -> Void
  let confirmBalance: (EstateRecord) -> Void
  let confirmDrawdown: (EstateRecord) -> Void
  let recordInstallmentPayment: (EstateRecord) -> Void
  let createLease: (EstateRecord) -> Void
  let chooseDebtSource: (EstateRecord) -> Void
  let savePlanning: (RealEstateProperty) -> Void
  let saveInputs: (RealEstateProperty, DocumentStamp) async throws -> Bool
  var planningPreview: RealEstatePlanningPreview? = nil

  @StateObject private var recordLoader = EstateReportLoader<EstateRecordsRequest, EstateRecordsResult>()
  @StateObject var financingLoader = EstateReportLoader<EstateReportKey, EstateFinancingValues>()
  @StateObject var projectionLoader = EstateReportLoader<EstateReportKey, RealEstateProjection>()
  @StateObject var valuationLoader = EstateReportLoader<EstateRecordsRequest, RealEstateHoldingsHistory>()
  @State var search = ""
  @State var kind: RealEstateKind?
  @State var status: String?
  @State var period: ReportPeriod = .month
  @State var range: ClosedRange<Date>?
  @State var yearly = false
  @State var cashBucket: String?
  @State var constructionMonth: String?
  @State var exportError: String?
  @Binding var planningTab: RealEstatePlanningTab
  @State var selectedID: UUID?
  @Environment(\.hidesFinancialValues) var hidden
  @Environment(\.previewsReportLoading) var previewsLoading
  @Environment(\.previewsEstateProjectionLoading) var previewsProjectionLoading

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

  var reportKey: EstateReportKey { .init(document: stamp, day: day, propertyID: objectID) }
  var recordsRequest: EstateRecordsRequest {
    let hasPeriod = [.journal, .cashFlow, .values].contains(section)
    return .init(report: .init(document: stamp, day: day, from: hasPeriod ? start : nil, propertyID: objectID),
      section: section, end: hasPeriod ? end : day, kind: kind, status: status,
      query: WorkbenchFormat.trimmed(search), hidden: hidden)
  }

  var body: some View {
    let request = recordsRequest
    let report = previewsLoading ? .loading : recordLoader.phase(for: request)
    let rows = report.value?.rows ?? []
    let annualCashFlow = section == .planning && planningTab == .annualCashFlow
    let usesNativePlanning = section == .planning
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if !usesNativePlanning || (scoped.count != 1 && !properties.isEmpty) {
        filters
      }
      if section == .units { unitsControl }
      if !usesNativePlanning, let error = report.error {
        EstateReportError(message: error)
      } else if section == .cashFlow {
        cashFlow(rows, showsTable: true, loading: report.isLoading)
      } else if section == .journal {
        table(rows, loading: report.isLoading)
        cashFlow(rows, showsTable: false, loading: report.isLoading)
      } else if section == .documents {
        documentSection(rows, loading: report.isLoading)
      } else if usesNativePlanning, scoped.count == 1, let property = scoped.first {
        let migrate = property.needsPlanningMigration
        EstateCalculatedReport(key: reportKey, document: stamp, interval: "Planning inputs", enabled: migrate, calculate: {
          property.withNativePlanningInputs
        }) { phase in
          if let ready = migrate ? phase.value : property {
            if migrate && ready.entries != property.entries {
              migratedInputsNotice(ready)
            }
            nativePlanning(ready, preparing: false)
          } else if let error = phase.error { EstateReportError(message: error) }
          else { reportPanel(L10n.text("Planning inputs")) { EstatePendingValues(["Details"]) } }
        }
      } else if usesNativePlanning {
        reportPanel(annualCashFlow ? planningTab.title : L10n.text("Property planning")) {
          Text(L10n.text(properties.isEmpty ? "Add a property to start its planning checklist."
            : annualCashFlow ? "Choose a property to view its annual cash flow."
            : "Choose the property you want to plan.")).foregroundStyle(.secondary)
          ForEach(scoped) { property in Button(property.name) { objectID = property.id } }
        }
      } else {
        switch section {
        case .units: unitsReport(rows, loading: report.isLoading)
        case .rental: rentalReport(rows, loading: report.isLoading)
        case .financing: financingReport()
        case .construction: constructionReport(rows, installments: report.value?.installments,
          bookings: report.value?.constructionBookings ?? [:], loading: report.isLoading)
        case .values: valuationsReport(rows, loading: report.isLoading)
        default: EmptyView()
        }
        if section == .rental {
          let leases = rows.filter { $0.entry.kind == .lease }
          let other = rows.filter { $0.entry.kind != .lease }
          if !leases.isEmpty || other.isEmpty { table(leases, lease: true, loading: report.isLoading) }
          if !other.isEmpty { table(other) }
        } else if section != .planning {
          table(rows, loading: report.isLoading)
        }

      }
    }
    .task(id: usesNativePlanning ? nil : request) { [document, scoped] in
      if !usesNativePlanning {
        await recordLoader.load(request, document: stamp, interval: "Property records") {
          try request.result(properties: scoped, document: document)
        }
      }
    }
    .onChange(of: hidden) { _, hidden in if hidden { search = "" } }
    .onChange(of: report.value?.rows.map(\.id)) { _, ids in
      if let ids, let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
    }
    .onChange(of: objectID) { _, _ in status = nil; constructionMonth = nil }
  }

  private func nativePlanning(_ property: RealEstateProperty, preparing: Bool) -> some View {
    EstateNativePlanning(property: property, properties: properties, document: document, day: day, stamp: stamp,
      preparing: preparing, open: open, add: add, switchPage: switchPage, save: savePlanning, saveInputs: saveInputs, objectID: $objectID,
      tab: $planningTab, preview: planningPreview)
      .id(property.id)
      .id(stamp.identity)
  }

  private func migratedInputsNotice(_ property: RealEstateProperty) -> some View {
    let message = Label(L10n.text("Save the recovered inputs in Cockpit to use them in every planning report."),
      systemImage: "square.and.arrow.down").font(.subheadline).foregroundStyle(.secondary)
    let action = Button(L10n.text("Save imported inputs")) { savePlanning(property) }
      .estateActionStyle().disabled(hidden)
    return Panel {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          message
          Spacer(minLength: 0)
          action
        }
        VStack(alignment: .leading, spacing: 6) {
          message.fixedSize(horizontal: false, vertical: true)
          action
        }
      }.padding(.horizontal, 15).padding(.vertical, 9)
    }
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

  private func table(_ rows: [EstateRecord], lease: Bool = false, loading: Bool = false) -> some View {
    let schema = columns(lease: lease)
    let title = lease ? L10n.text("Leases") : tableTitle
    return EstateTable(title: title, headers: schema.titles,
      rows: rows.map { tableRow($0, lease: lease) },
      financialColumns: schema.amounts, selection: $selectedID, open: { id in
        if let row = rows.first(where: { $0.id == id }) { open(row) }
      }, actions: { id in
        guard let row = rows.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
        return AnyView(rowActions(row))
      }, loading: loading)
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

  private func columns(lease: Bool) -> (titles: [String], amounts: Set<Int>) {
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
      return ([date, name, object, status, amount, L10n.text("Outstanding debt")], [4, 5])
    case .construction:
      return ([date, name, object, status, amount, L10n.text("Share of disbursement (%)")], [4, 5])
    case .values:
      return ([date, name, object, status, L10n.text("Property value"), L10n.text("Ownership (%)")], [4, 5])
    default:
      return ([name, object, type, date, status, amount], [5])
    }
  }

  private func tableRow(_ row: EstateRecord, lease: Bool) -> EstateTableRow {
    let entry = row.entry
    let dateCell = EstateCell(text: WorkbenchFormat.dayLabel(entry.day), sortKey: entry.day)
    let name = EstateCell(text: entry.name, label: entry.kind.title)
    let owner = EstateCell(text: row.owner.name, label: row.relation?.name)
    let value = EstateCell.money(entry.cashAmount ?? entry.number("amount"), currency: row.owner.currency)
    let tag = estateRecordStatus(row, at: day, document: document)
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
      let balance = entry.kind == .loan ? row.owner.observedLoanBalance(for: entry, through: day, in: document) : nil
      let balanceHint = entry.kind == .loan && balance == nil ? L10n.text("Loan balance unavailable") : nil
      let loanLabel = if entry.kind == .balance { L10n.text("Statement reconciliation") }
      else if entry.kind == .loan && !hidden && entry.number("rate") != nil {
        entry.kind.title + " · " + WorkbenchFormat.number(entry.values["rate"]) + " %"
      } else { entry.kind.title }
      cells = [dateCell, .init(text: entry.name, label: loanLabel), owner, state, value,
        .money(balance, currency: row.owner.currency, label: balanceHint)]
    case .construction:
      let conflict = entry.kind == .milestone && entry.planned
        && (row.owner.plannedConstructionEnd.map { entry.day > $0 } ?? false)
      cells = [dateCell, name, owner, conflict ? .init(text: L10n.text("Review date")) : state,
        value, numberCell(entry, "rate")]
    case .values:
      cells = [dateCell, .init(text: entry.name, label: entry.values["source"]), owner, state,
        .money(entry.number("amount").map { $0 * row.owner.fraction }, currency: row.owner.currency),
        .init(text: WorkbenchFormat.number(row.owner.sharePercent) + " %", rawAmount: row.owner.sharePercent, sensitive: true)]
    default: cells = [name, owner, .init(text: entry.kind.title), dateCell, state, value]
    }
    return EstateTableRow(id: row.id, cells: cells)
  }

  func numberCell(_ entry: RealEstateEntry, _ key: String) -> EstateCell {
    EstateCell(text: WorkbenchFormat.number(entry.values[key]), rawAmount: entry.values[key], sensitive: true)
  }

  func fileTitle(_ entry: RealEstateEntry) -> String? {
    estateRecordFileTitle(entry)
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
      if row.entry.transactionID != nil && !row.entry.hasCurrentLink(in: document, currency: row.owner.currency) {
        Button(L10n.text("Repair payment link")) { open(row) }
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
        if row.entry.planned { Button(L10n.text("Confirm loan")) { confirmLoan(row) } }
        Button(L10n.text("Record disbursement")) { add(.draw, row.owner, row.id) }
        Button(L10n.text("Loan payment")) { add(.payment, row.owner, row.id) }.disabled(row.entry.planned)
        Button(RealEstateKind.balance.addTitle) { confirmBalance(row) }
      }
      Button(L10n.text("Remove"), role: .destructive) { remove(row) }
    } label: {
      Image(systemName: "ellipsis.circle")
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel(L10n.text("Actions")).disabled(hidden)
  }
}
