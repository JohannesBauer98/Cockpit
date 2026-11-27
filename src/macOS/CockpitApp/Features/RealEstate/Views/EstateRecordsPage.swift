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
  let switchPage: (RealEstateSection) -> Void
  let openRentReceipts: (RealEstateProperty, [RealEstateEntry]) -> Void
  let confirmLoan: (EstateRecord) -> Void
  let confirmBalance: (EstateRecord) -> Void
  let confirmDrawdown: (EstateRecord) -> Void
  let recordInstallmentPayment: (EstateRecord) -> Void
  let journalDates: ClosedRange<Date>?
  let journalFilter: EstateJournalFilter
  let journalSearch: String
  @Binding var showsMaintenance: Bool
  @Binding var showsLeases: Bool
  @Binding var cashBucket: String?
  @Binding var cashSelection: EstateCashSelection?
  @Binding var cashSave: EstateCashSave?
  @Binding var selectedLoanID: UUID?

  @StateObject private var recordLoader = EstateReportLoader<EstateRecordsRequest, EstateRecordsResult>()
  @StateObject var financingLoader = EstateReportLoader<EstateReportKey, EstateFinancingValues>()
  @StateObject var projectionLoader = EstateReportLoader<EstateReportKey, RealEstateProjection>()
  @State var search = ""
  @State private var filterKind: RealEstateKind?
  var kind: RealEstateKind? {
    section == .units ? (showsMaintenance ? .maintenance : .unit) : filterKind
  }
  @State var status: String?
  @State var period: ReportPeriod = .month
  @State var range: ClosedRange<Date>?
  @State var yearly = false
  @State var showsCashBookings = false
  @State var cashBookingProperty: UUID?
  @State var showsAllCashBookings = false
  @State var constructionMonth: String?
  @State var selectedInstallmentID: UUID?
  @State var showConstructionDetails: Bool?
  @State var selectedID: UUID?
  @State private var showsAllJournalBookings = false
  @State private var showsJournalLinkReview = false
  @Environment(\.hidesFinancialValues) var hidden
  @Environment(\.previewsReportLoading) var previewsLoading
  @Environment(\.previewsEstateProjectionLoading) var previewsProjectionLoading
  @Environment(\.previewsEstateConstructionFundingTable) var previewsConstructionTable
  @Environment(\.previewsEstateCashBookings) var previewsCashBookings

  var day: String { WorkbenchFormat.iso(date) }
  var month: String { String(day.prefix(7)) }
  var start: String {
    if period == .month { return month + "-01" }
    if section == .cashFlow, period == .halfYear || period == .year,
      let current = WorkbenchFormat.day(month + "-01"),
      let first = WorkbenchFormat.calendar.date(byAdding: .month, value: period == .halfYear ? -5 : -11, to: current) {
      return WorkbenchFormat.iso(first)
    }
    if period == .yearToDate { return String(day.prefix(4)) + "-01-01" }
    let value = period == .custom ? range?.lowerBound : period.startDate(ending: date)
    return value.map { WorkbenchFormat.iso($0) } ?? "0001-01-01"
  }
  var end: String {
    let limit = period == .custom ? range.map { WorkbenchFormat.iso($0.upperBound) } ?? day : day
    return section == .cashFlow ? min(limit, day) : limit
  }
  var monthOfReport: String { String(end.prefix(7)) }
  var scoped: [RealEstateProperty] {
    let selection = properties.filter { objectID == nil || $0.id == objectID }
    return section == .construction ? EstateWorkspaceSelection.constructionProjects(selection) : selection
  }

  var reportKey: EstateReportKey { .init(document: stamp, day: day, propertyID: objectID) }
  var recordsRequest: EstateRecordsRequest {
    let hasPeriod = [.journal, .cashFlow, .values].contains(section)
    return .init(report: .init(document: stamp, day: day, from: hasPeriod ? start : nil, propertyID: objectID),
      section: section, end: hasPeriod ? end : day, kind: kind, status: status,
      query: [.financing, .cashFlow].contains(section) ? "" : WorkbenchFormat.trimmed(search), hidden: hidden,
      journalFilter: section == .journal && !showsAllJournalBookings ? journalFilter : .all)
  }

  var body: some View {
    let request = recordsRequest
    let report = previewsLoading ? .loading : recordLoader.phase(for: request)
    let rows = report.value?.rows ?? []
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if section == .units { unitsControl }
      if section == .rental { rentalControl }
      if section == .journal && journalFilter != .all { journalControl }
      if section != .financing && section != .cashFlow { filters }
      if let error = report.error {
        EstateReportError(message: error)
      } else if section == .values {
        EstateValuationsPage(properties: scoped, document: document, reportKey: reportKey,
          start: start, end: end, interval: reportInterval, rows: rows, loading: report.isLoading,
          open: open)
      } else if section == .cashFlow {
        cashFlow(rows, loading: report.isLoading)
      } else if section == .journal {
        journal(rows, loading: report.isLoading)
      } else if section == .units {
        unitsReport(report.value?.unitScopeRows ?? [], loading: report.isLoading)
        table(rows, loading: report.isLoading)
      } else {
        switch section {
        case .rental:
          if !showsLeases { rentalReport(rows, loading: report.isLoading) }
        case .financing: financingReport()
        case .construction: constructionReport(rows, installments: report.value?.installments,
          bookings: report.value?.constructionBookings ?? [:], loading: report.isLoading)
        default: EmptyView()
        }
        if section == .rental {
          if showsLeases {
            let leases = rows.filter { $0.entry.kind == .lease }
            let other = rows.filter { $0.entry.kind != .lease }
            if kind == nil || kind == .lease { table(leases, lease: true, loading: report.isLoading) }
            if kind != .lease && !other.isEmpty { table(other) }
          }
        } else if section == .financing {
          let unassigned = rows.filter { $0.entry.kind != .loan && $0.relation?.kind != .loan }
          if !unassigned.isEmpty {
            DisclosureGroup(L10n.text("Unassigned loan records")) {
              table(unassigned).padding(.top, 8)
            }.padding(.horizontal, WorkbenchStyle.panelInset)
          }
        } else if section == .construction {
          DisclosureGroup(L10n.text("Recorded and planned transactions")) {
            table(rows, loading: report.isLoading).padding(.top, 8)
          }.padding(.horizontal, WorkbenchStyle.panelInset)
        } else {
          table(rows, loading: report.isLoading)
        }

      }
    }
    .task(id: request) { [document, scoped] in
      await recordLoader.load(request, document: stamp, interval: "Property records") {
        try request.result(properties: scoped, document: document)
      }
    }
    .onAppear {
      if section == .journal, let journalDates {
        range = journalDates
        period = .custom
        if !hidden { search = journalSearch }
      } else if section == .cashFlow {
        period = .halfYear
      } else if section == .values {
        period = .year
      }
    }
    .onChange(of: hidden) { _, hidden in if hidden { search = "" } }
    .onChange(of: report.value?.rows.map(\.id)) { _, ids in
      if let ids, let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
    }
    .onChange(of: objectID) { _, _ in
      status = nil
      constructionMonth = nil
      selectedInstallmentID = nil
      if case .receipts = journalFilter { showsAllJournalBookings = true }
      cashBookingProperty = nil
    }
  }

  private var filters: some View {
    let onReset: (() -> Void)? = hasFilters ? { reset() } : nil
    return EstateFilterPanel(searchLabel: searchLabel, search: $search, reset: onReset) {
      if section.kinds.count > 1 && section != .units && (section != .rental || showsLeases) { kindFilter }
      if !statusChoices.isEmpty { statusFilter }
      if showsPeriod { periodControl }
      if section == .values { EstatePropertyScope(properties: properties, selection: $objectID) }
    }
  }

  private var kindFilter: some View {
    let values: [RealEstateKind?] = [nil] + section.kinds.map { Optional($0) }
    let title = section == .journal ? L10n.text("All transaction types") : L10n.text("All record types")
    return EstateChoice<RealEstateKind?>(title: L10n.text("Type"), symbol: "line.3.horizontal.decrease",
      selection: $filterKind, values: values) { $0?.title ?? title }
  }

  private var statusFilter: some View {
    let values: [String?] = [nil] + statusChoices.map { Optional($0) }
    let useFilter = section == .units && !showsMaintenance
    let title = section == .values ? "Source" : useFilter ? "Use" : "Status"
    let all = section == .values ? "All valuation sources" : useFilter ? "All uses" : "All statuses"
    return EstateChoice<String?>(title: L10n.text(title), symbol: "line.3.horizontal.decrease",
      selection: $status, values: values) {
        $0.map(estateRecordStatusTitle) ?? L10n.text(all)
      }
  }

  private var showsPeriod: Bool {
    [.journal, .values, .cashFlow].contains(section) || (section == .rental && !showsLeases)
  }

  private var unitsControl: some View {
    Picker(L10n.text("Type"), selection: Binding(get: { kind == .maintenance ? true : false }, set: {
      showsMaintenance = $0
      status = nil
      search = ""
      selectedID = nil
    })) {
      Text(L10n.text("Units")).tag(false)
      Text(L10n.text("Maintenance")).tag(true)
    }.labelsHidden().pickerStyle(.segmented).fixedSize()
    .accessibilityIdentifier("estate.unitsMode")
  }

  private var rentalControl: some View {
    Picker(L10n.text("Rental management"), selection: Binding(get: { showsLeases }, set: {
      showsLeases = $0
      filterKind = nil
      status = nil
      search = ""
    })) {
      Text(L10n.text("Rent payments")).tag(false)
      Text(L10n.text("Leases")).tag(true)
    }.labelsHidden().pickerStyle(.segmented).fixedSize()
  }

  private var journalControl: some View {
    let label = journalFilter == .operating ? L10n.text("Cash flow bookings") : L10n.text("Rent payments")
    return Picker(L10n.text("Transaction type"), selection: $showsAllJournalBookings) {
      Text(label).tag(false)
      Text(L10n.text("All bookings")).tag(true)
    }.labelsHidden().pickerStyle(.segmented).fixedSize()
      .onChange(of: showsAllJournalBookings) { _, all in
        filterKind = nil
        if !hidden { search = all ? "" : journalSearch }
      }
  }

  var periodControl: some View {
    let periods: [ReportPeriod] = switch section {
    case .rental: [.month, .custom]
    case .journal: [.month, .quarter, .halfYear, .yearToDate, .year, .all, .custom]
    default: [.month, .halfYear, .yearToDate, .year, .all, .custom]
    }
    return ChartPeriodControl(periods: periods,
      period: $period, dates: range ?? (date...date), applyDates: { range = $0 }) { current in
        SelectionFieldLabel(title: section == .cashFlow && current == .year ? L10n.text("12 months")
          : section == .values && current == .all ? L10n.text("Full history")
          : current == .month ? L10n.text("Current month") : current.title, symbol: "calendar")
      }
  }

  private var hasFilters: Bool {
    (section != .values && objectID != nil) || status != nil || (section != .units && kind != nil)
      || !search.isEmpty || period != defaultPeriod || showsJournalLinkReview
  }

  private var defaultPeriod: ReportPeriod {
    section == .cashFlow ? .halfYear : section == .values ? .year : .month
  }

  private func reset() {
    if section != .values { objectID = nil }
    status = nil
    filterKind = nil
    search = ""
    period = defaultPeriod
    range = nil
    showsJournalLinkReview = false
    if section == .journal { showsAllJournalBookings = true }
  }

  private var searchLabel: String {
    switch section {
    case .units: L10n.text(showsMaintenance ? "Search maintenance…" : "Search units…")
    case .journal: L10n.text("Search transactions …")
    case .rental: L10n.text(showsLeases ? "Search leases…" : "Search rent payments…")
    case .values: L10n.text("Search valuations…")
    default: L10n.text("Search property records…")
    }
  }

  private var statusChoices: [String] {
    switch section {
    case .units: return kind == .maintenance ? ["overdue", "scheduled", "ordered", "completed"] :
      ["rented", "vacant", "owner", "planned", "upcoming", "unknown"]
    case .rental: return ["active", "upcoming", "ended", "planned"]
    case .construction: return ["planned", "confirmed"]
    case .values:
      return Set(scoped.flatMap(\.entries).filter { $0.kind == .valuation }
        .compactMap(valuationSource)).sorted()
    default: return []
    }
  }

  private func table(_ rows: [EstateRecord], lease: Bool = false, loading: Bool = false) -> some View {
    let schema = columns(lease: lease)
    let title = lease ? L10n.text("Leases") : tableTitle
    let unitSection = section == .units
    let count: String? = if !unitSection || loading { nil }
    else if rows.count == 1 { L10n.text(showsMaintenance ? "1 maintenance task" : "1 unit") }
    else { L10n.text(showsMaintenance ? "%lld maintenance tasks" : "%lld units", rows.count) }
    let actions: (UUID) -> AnyView = { id in
      guard let row = rows.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
      if unitSection {
        return AnyView(Button(L10n.text("Edit")) { open(row) }.estateActionStyle().disabled(hidden)
          .accessibilityLabel(L10n.text("Edit %@", row.entry.name)))
      }
      return AnyView(rowActions(row))
    }
    return EstateTable(title: title, headers: schema.titles,
      rows: rows.map { tableRow($0, lease: lease) },
      financialColumns: schema.amounts, selection: $selectedID, open: { id in
        if let row = rows.first(where: { $0.id == id }) { open(row) }
      }, actions: actions, loading: loading, emptyMessage: unitSection && showsMaintenance && !hasFilters
        ? L10n.text("No maintenance recorded") : nil, actionWidth: unitSection ? 96 : 52, trailingText: count)
  }

  private func journal(_ rows: [EstateRecord], loading: Bool) -> some View {
    let reviewIDs = Set(rows.filter { $0.needsPaymentLinkReview(in: document) }.map(\.id))
    let visible = showsJournalLinkReview ? rows.filter { reviewIDs.contains($0.id) } : rows
    let records = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let count = visible.count == 1 ? L10n.text("1 booking") : L10n.text("%lld bookings", visible.count)
    let showReviewAction = showsJournalLinkReview || !reviewIDs.isEmpty
    let actions: (UUID) -> AnyView = { id in
      guard let row = records[id] else { return AnyView(EmptyView()) }
      return AnyView(journalRowActions(row, needsReview: reviewIDs.contains(id)))
    }
    let reviewAction: (() -> AnyView)? = showReviewAction ? { AnyView(journalReviewButton(count: reviewIDs.count)) } : nil
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      EstateTable(title: L10n.text("Booking list"), subtitle: loading ? reportInterval : reportInterval + " · " + count,
        headers: [L10n.text("Date"), L10n.text("Booking and property"), L10n.text("Account assignment"), L10n.text("Amount")],
        rows: visible.map { journalRow($0, needsReview: reviewIDs.contains($0.id)) }, financialColumns: [3],
        selection: $selectedID, open: { id in if let row = records[id] { open(row) } },
        actions: actions, loading: loading, emptyMessage: showsJournalLinkReview ? L10n.text("No payment links to review") : nil,
        actionWidth: 122, trailingAction: reviewAction, columnWidths: [0: 85, 1: 175, 2: 144])
      journalPaymentSummary(visible, reviewingLinks: showsJournalLinkReview, loading: loading)
    }
  }

  private func journalReviewButton(count: Int) -> some View {
    let title = showsJournalLinkReview ? L10n.text("Show all bookings")
      : count == 1 ? L10n.text("1 payment link to review") : L10n.text("%lld payment links to review", count)
    return Button {
      showsJournalLinkReview.toggle()
      selectedID = nil
    } label: {
      Label(title, systemImage: showsJournalLinkReview ? "line.3.horizontal.decrease" : "exclamationmark.triangle")
        .foregroundStyle(showsJournalLinkReview ? WorkbenchStyle.teal : WorkbenchStyle.gold)
    }
  }

  private func journalRow(_ row: EstateRecord, needsReview: Bool) -> EstateTableRow {
    let entry = row.entry
    let details = [row.owner.name, row.relation?.name, entry.name == entry.kind.title ? nil : entry.kind.title]
      .compactMap { $0 }.joined(separator: " · ")
    let linked = !entry.planned && entry.transactionID != nil && !needsReview
    let account = linked ? document.transactions.first { $0.id == entry.transactionID }.flatMap { transaction in
      document.accounts.first { $0.id == transaction.ownerId }?.name
    } : nil
    let status = if entry.kind.alwaysPlanned { L10n.text("Recurring template") }
      else if entry.planned { L10n.text("Planned") }
      else if needsReview { L10n.text("Review payment link") }
      else { linked ? L10n.text("Linked to account") : L10n.text("Property journal only") }
    let amount = entry.cashAmount ?? entry.reserveCashAmount ?? entry.number("amount")
    var value = EstateCell.money(amount, currency: row.owner.currency)
    if let amount, !hidden { value.valueTint = amount < 0 ? WorkbenchStyle.negative : amount > 0 ? WorkbenchStyle.teal : nil }
    return EstateTableRow(id: row.id, cells: [
      .init(text: WorkbenchFormat.dayLabel(entry.day), sortKey: entry.day),
      .init(text: entry.name, label: details),
      .init(text: status, pill: linked, label: account, pillTint: needsReview ? WorkbenchStyle.gold : nil),
      value
    ])
  }

  private func journalRowActions(_ row: EstateRecord, needsReview: Bool) -> some View {
    HStack(spacing: 10) {
      Button(L10n.text(needsReview ? "Assign" : "Edit")) { open(row) }
        .estateActionStyle().disabled(hidden)
        .accessibilityLabel(L10n.text(needsReview ? "Assign account transaction for %@" : "Edit %@", row.entry.name))
      rowActions(row, includesEdit: false)
    }
  }

  private var tableTitle: String {
    switch section {
    case .units: kind == .maintenance ? L10n.text("Maintenance tasks") : L10n.text("Unit register")
    case .rental: L10n.text("Leases and records")
    case .financing: L10n.text("Loan register")
    case .construction: L10n.text("Milestones and drawdowns")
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
      return ([L10n.text("Unit"), L10n.text("Area (m²)"), L10n.text("Rooms"), L10n.text("Use")], [1, 2])
    case .units:
      return ([L10n.text("Maintenance task"), L10n.text("Due date"), status, L10n.text("Budget"), L10n.text("Recorded costs")], [3, 4])
    case .rental where lease:
      return ([name, object, L10n.text("Start date"), L10n.text("Base rent"), L10n.text("Utilities"), status], [3, 4])
    case .financing:
      return ([date, name, object, status, amount, L10n.text("Outstanding debt")], [4, 5])
    case .construction:
      return ([date, name, object, status, amount, L10n.text("Share of disbursement (%)")], [4, 5])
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
    let stateText = tag == "upcoming" ? L10n.text("Starts on %@", WorkbenchFormat.dayLabel(entry.day)) : estateRecordStatusTitle(tag)
    let state = EstateCell(text: stateText,
      pill: ["active", "rented", "confirmed", "completed"].contains(tag), sortKey: tag == "upcoming" ? entry.day : nil)
    let cells: [EstateCell]
    switch section {
    case .units where kind != .maintenance:
      let floor = WorkbenchFormat.trimmed(entry.values["floor"] ?? "")
      let label = [row.owner.name, floor].filter { !$0.isEmpty }.joined(separator: " · ")
      var use = state
      if tag == "vacant" { use.pillTint = WorkbenchStyle.gold }
      cells = [.init(text: entry.name, label: label), numberCell(entry, "area"), numberCell(entry, "rooms"), use]
    case .units:
      let expense = row.reference("expenseID")
      let due = row.maintenanceDueDay
      let paid = expense.flatMap {
        !$0.planned && $0.day <= day && $0.hasCurrentLink(in: document, currency: row.owner.currency) ? $0.number("amount") : nil
      }
      let maintenanceStatus = row.maintenanceOverdue(at: day)
        ? EstateCell(text: L10n.text("Overdue"), pill: false, label: stateText, pillTint: WorkbenchStyle.negative) : state
      cells = [.init(text: entry.name, label: [row.owner.name, row.relation?.name].compactMap { $0 }.joined(separator: " · ")),
        .init(text: WorkbenchFormat.dayLabel(due), sortKey: due), maintenanceStatus, value, .money(paid, currency: row.owner.currency)]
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
    default: cells = [name, owner, .init(text: entry.kind.title), dateCell, state, value]
    }
    return EstateTableRow(id: row.id, cells: cells)
  }

  func numberCell(_ entry: RealEstateEntry, _ key: String) -> EstateCell {
    EstateCell(text: WorkbenchFormat.number(entry.values[key]), rawAmount: entry.values[key], sensitive: true)
  }

  func rowActions(_ row: EstateRecord, includesEdit: Bool = true) -> some View {
    Menu {
      if includesEdit { Button(L10n.text("Edit")) { open(row) } }
      if section != .journal, row.entry.transactionID != nil,
        !row.entry.hasCurrentLink(in: document, currency: row.owner.currency) {
        Button(L10n.text("Repair payment link")) { open(row) }
      } else if section == .journal && !row.entry.planned && row.entry.kind.isCashFlow && row.entry.transactionID == nil {
        Button(L10n.text("Link to account transaction")) { open(row) }
      }
      if row.entry.kind == .lease {
        Button(L10n.text("Record rent payment")) { add(.rent, row.owner, row.id) }
        Button(L10n.text("Change rent")) { add(.rentChange, row.owner, row.id) }
        Button(L10n.text("Record move-out")) { moveOut(row) }.disabled(row.entry.planned)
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
