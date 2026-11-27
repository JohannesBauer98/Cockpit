import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

private struct EstateCashBookingsPreviewKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  package var previewsEstateCashBookings: Bool {
    get { self[EstateCashBookingsPreviewKey.self] }
    set { self[EstateCashBookingsPreviewKey.self] = newValue }
  }
}

private struct EstateCashRequest: Hashable, Sendable {
  let records: EstateRecordsRequest
  let bucketLength: Int
}

private struct EstateCashReport: Sendable {
  let buckets: [String: RealEstateCashTotals?]
  let operatingBuckets: [String: RealEstateCashTotals?]
  let reserveBuckets: [String: RealEstateCashTotals?]
  let byProperty: [UUID: [String: RealEstateCashTotals?]]
  let constructionInterestPeriods: Set<String>

  nonisolated init(rows: [EstateRecord], document: PortfolioDocument, request: EstateCashRequest) throws {
    let movements = rows.map { RealEstateMovement(entry: $0.entry, property: $0.owner) }
    try Task.checkCancellation()
    buckets = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: request.bucketLength,
      includeReserves: true)
    let operating = rows.filter { $0.entry.isRecordedOperatingPayment }
    operatingBuckets = RealEstateCashTotals.aggregate(
      operating.map { RealEstateMovement(entry: $0.entry, property: $0.owner) },
      in: document, bucketLength: request.bucketLength)
    reserveBuckets = RealEstateCashTotals.aggregate(
      movements.filter { $0.entry.kind == .reserve }, in: document, bucketLength: request.bucketLength,
      includeReserves: true)
    constructionInterestPeriods = Set(operating.filter { $0.entry.kind == .constructionInterest }
      .map { String($0.entry.day.prefix(request.bucketLength)) })
    byProperty = try Dictionary(grouping: operating, by: { $0.owner.id }).mapValues { rows in
      try Task.checkCancellation()
      return RealEstateCashTotals.aggregate(rows.map { RealEstateMovement(entry: $0.entry, property: $0.owner) },
        in: document, bucketLength: request.bucketLength)
    }
  }
}

private struct EstateJournalSummaryRequest: Hashable, Sendable {
  let records: EstateRecordsRequest
  let reviewingLinks: Bool
}

private struct EstateJournalSummary: Sendable {
  let totals: RealEstateCashTotals?
  let hasOperatingPayments: Bool
}

extension EstateRecordsPage {
  func cashFlow(_ rows: [EstateRecord], loading: Bool) -> some View {
    let request = EstateCashRequest(records: recordsRequest, bucketLength: yearly ? 4 : 7)
    return EstateCalculatedReport(key: request, document: stamp, interval: "Property cash flow", enabled: !loading,
      calculate: { [document] in try EstateCashReport(rows: rows, document: document, request: request) }) { phase in
      if let error = phase.error { EstateReportError(message: error) }
      else { cashFlowWorkspace(phase.value, loading: loading || phase.isLoading) }
    }
  }

  private func cashBucketDay(_ key: String) -> String {
    key.count == 4 ? key + "-01-01" : key.count == 7 ? key + "-01" : key
  }

  func journalPaymentSummary(_ rows: [EstateRecord], reviewingLinks: Bool, loading: Bool) -> some View {
    let request = EstateJournalSummaryRequest(records: recordsRequest, reviewingLinks: reviewingLinks)
    return EstateCalculatedReport(key: request, document: stamp, interval: "Journal payment summary", enabled: !loading,
      calculate: { [document] in
        let payments = rows.filter { $0.entry.isRecordedOperatingPayment }
        let totals = RealEstateCashTotals.aggregate(payments.map { RealEstateMovement(entry: $0.entry, property: $0.owner) },
          in: document, bucketLength: 0)[""] ?? nil
        return EstateJournalSummary(totals: totals, hasOperatingPayments: !payments.isEmpty)
      }) { phase in
      Panel {
        VStack(alignment: .leading, spacing: 12) {
          PanelTitle(title: L10n.text("Payment summary for this selection"),
            subtitle: L10n.text("Operating payments at the ownership share in portfolio currency")) {
            Button(L10n.text("Open cash flow")) { switchPage(.cashFlow) }.estateActionStyle()
          }
          if let error = phase.error { Text(error).font(.caption).foregroundStyle(.secondary) }
          else {
            let totals = phase.value?.totals
            let pending = loading || phase.isLoading
            let values: [(String, Decimal?)] = [
              ("Income", totals?.income), ("Expenses", totals.map { -($0.expenses + $0.interest + $0.principal) }),
              ("Balance", totals?.net)
            ]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 14, alignment: .leading), count: 3),
              alignment: .leading, spacing: 10) {
              ForEach(values, id: \.0) { title, amount in
                VStack(alignment: .leading, spacing: 4) {
                  Text(L10n.text(title)).font(.caption).foregroundStyle(.secondary)
                  LoadingValueLabel(isLoading: pending && !hidden, width: 80, height: 11,
                    loadingLabel: L10n.text("Calculating…")) {
                    FinancialValue(estateMoney(amount, document.baseCurrency)).font(.title3.weight(.semibold)).monospacedDigit()
                  }
                }.accessibilityElement(children: .combine)
              }
            }
            if let summary = phase.value, summary.totals == nil {
              Text(L10n.text(summary.hasOperatingPayments ? "Some values are unavailable" : "No operating bookings"))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }.padding(WorkbenchStyle.panelInset)
      }
    }
  }

  private func cashFlowWorkspace(_ report: EstateCashReport?, loading: Bool) -> some View {
    let buckets = report?.operatingBuckets ?? [:]
    let first = start == "0001-01-01" ? report?.buckets.keys.min().map(cashBucketDay) ?? end : start
    let window = EstateCashWindow(start: first, end: end, yearly: yearly)
    let keys = EstateWorkspaceSelection.cashPeriods(from: first, through: end, yearly: yearly)
    let periods = keys.compactMap { key in window.period(for: max(cashBucketDay(key), first), reportingDay: day) }
    let active = EstateWorkspaceSelection.cashPeriod(selected: cashBucket, available: Set(keys))
    let selected = periods.first { $0.key == active }
    let selection = EstateCashSelection(window: window, period: selected,
      bookingPropertyID: showsCashBookings ? cashBookingProperty : nil)
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      Panel {
        WorkbenchColumns(minimumPrimaryWidth: 445, secondaryWidth: 270, spacing: 10) {
          VStack(alignment: .leading, spacing: 12) {
            cashChartHeader(selected)
            cashTrend(periods, active: selected, buckets: buckets, loading: loading)
          }
          cashSummary(report, selected: selected, loading: loading)
        }.padding(10)
      }
      cashDetailPanel(report, selected: selected, loading: loading)
    }
    .onChange(of: selection, initial: true) { _, selection in
      cashSelection = selection
    }
    .onAppear { if previewsCashBookings { showsCashBookings = true } }
    .onChange(of: cashSave, initial: true) { _, save in
      guard let save else { return }
      showsCashBookings = true
      cashBookingProperty = save.propertyID
      showsAllCashBookings = !save.operating
      search = ""
      if let booked = window.period(for: save.day, reportingDay: day) {
        cashBucket = booked.key
        if start != "0001-01-01", save.day < window.start || save.day > window.end,
          let first = WorkbenchFormat.day(booked.start), let last = WorkbenchFormat.day(booked.end) {
          range = first...last
          period = .custom
        }
      }
      cashSave = nil
    }
  }

  private func cashChartHeader(_ selected: EstateCashPeriod?) -> some View {
    let title = L10n.text("Cash flow over time")
    let subtitle = L10n.text("Ownership share in portfolio currency") + " · " + document.baseCurrency
    let controls = cashChartControls(selected)
    return ViewThatFits(in: .horizontal) {
      PanelTitle(title: title, subtitle: subtitle) { controls }
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(title: title, subtitle: subtitle) { EmptyView() }
        controls
      }
    }.padding([.horizontal, .top], 8)
  }

  private func cashChartControls(_ selected: EstateCashPeriod?) -> some View {
    let grouping = Binding(get: { yearly }, set: { value in
      if let selected { cashBucket = String(selected.end.prefix(value ? 4 : 7)) }
      yearly = value
    })
    return HStack {
      periodControl
      Picker(L10n.text("Grouping"), selection: grouping) {
        Text(L10n.text("Month")).tag(false)
        Text(L10n.text("Year")).tag(true)
      }.labelsHidden().pickerStyle(.segmented).fixedSize()
      if objectID != nil {
        Button(L10n.text("Clear property filter")) { objectID = nil }.estateActionStyle()
      }
    }.fixedSize(horizontal: true, vertical: false)
  }

  private func cashTrend(_ periods: [EstateCashPeriod], active: EstateCashPeriod?,
    buckets: [String: RealEstateCashTotals?], loading: Bool
  ) -> some View {
    let income = L10n.text("Income")
    let costs = L10n.text("Operating costs")
    let financing = L10n.text("Financing costs")
    let net = L10n.text("Running cash flow")
    let points = periods.flatMap { period -> [EstatePoint] in
      guard let totals = buckets[period.key] ?? nil else { return [] }
      let date = cashBucketDay(period.key)
      var bars = estatePoints(day: date, values: [
        (income, totals.income), (costs, -totals.expenses), (net, totals.net)
      ])
      if let day = WorkbenchFormat.day(date) {
        bars.insert(EstatePoint(date: day, series: financing, value: -(totals.interest + totals.principal),
          barBase: -totals.expenses), at: min(bars.count, 2))
      }
      return bars
    }
    let missing = Set(buckets.compactMap { $0.value == nil ? cashBucketDay($0.key) : nil })
    let empty = Set(periods.filter { !buckets.keys.contains($0.key) }.map { cashBucketDay($0.key) })
    return EstateTimeChart(title: L10n.text("Cash flow over time"), subtitle: "", currency: document.baseCurrency,
      points: points, style: .bars, incomplete: !missing.isEmpty,
      periods: .init(ends: periods.map { cashBucketDay($0.key) }, selected: active.map { cashBucketDay($0.key) },
        monthly: !yearly, series: [income, costs, financing, net], unavailable: missing,
        gapLegend: missing.isEmpty ? nil : L10n.text("Some values are unavailable"),
        seriesColors: [income: WorkbenchStyle.teal, costs: WorkbenchStyle.gold,
          financing: WorkbenchStyle.purple, net: .primary],
        inspectionLabel: L10n.text("Recorded bookings"), stackedBars: true, pointSeries: net, empty: empty,
        select: { cashBucket = String($0.prefix(yearly ? 4 : 7)) }),
      loading: loading, loadingLegendItems: 4, embedded: true)
  }

  private func cashSummary(_ report: EstateCashReport?, selected: EstateCashPeriod?, loading: Bool) -> some View {
    let bucket = selected?.key ?? ""
    let currency = document.baseCurrency
    let totals = report?.operatingBuckets[bucket] ?? nil
    let hasOperating = report?.operatingBuckets.keys.contains(bucket) == true
    let hasReserves = report?.reserveBuckets.keys.contains(bucket) == true
    let reserves = report?.reserveBuckets[bucket] ?? nil
    let afterReserves = (report?.operatingBuckets[bucket] ?? .empty).flatMap { totals in
      reserves.map { totals.net + $0.reserveMovements }
    }
    return BookingCard(selected?.title ?? L10n.text("Selected period")) {
      if let selected { Text(selected.interval).font(.caption).foregroundStyle(.secondary) }
      VStack(alignment: .leading, spacing: 4) {
        LoadingValueLabel(isLoading: loading && !hidden, width: 105, height: 18, loadingLabel: L10n.text("Calculating…")) {
          FinancialValue(estateMoney(totals?.net, currency))
            .font(.title.weight(.semibold)).monospacedDigit()
            .foregroundStyle(!hidden && (totals?.net ?? 0) < 0 ? WorkbenchStyle.negative : .primary)
        }
        Text(L10n.text("Running cash flow")).font(.subheadline).foregroundStyle(.secondary)
      }
      if !loading && !hidden && totals == nil {
        Text(L10n.text(hasOperating ? "Some values are unavailable" : "No operating bookings"))
          .font(.caption).foregroundStyle(.secondary)
      }
      valueLine("Income", totals?.income, currency, loading: loading)
      valueLine("Operating costs", totals.map { -$0.expenses }, currency, loading: loading)
      valueLine("Financing costs", totals.map { -($0.interest + $0.principal) }, currency, loading: loading)
      if !hidden && hasReserves {
        Divider()
        valueLine("Reserve movements", reserves?.reserveMovements, currency)
        valueLine("Cash flow after reserves", afterReserves, currency)
      }
      if !hidden && report?.constructionInterestPeriods.contains(bucket) == true {
        Text(L10n.text("Includes recorded construction interest")).font(.caption).foregroundStyle(.secondary)
      }
      Button(L10n.text("Cash flow bookings"), systemImage: "list.bullet.rectangle") { showCashBookings(for: nil) }
        .estateActionStyle().disabled(selected == nil)
    }.labeledContentStyle(EstateReportValueStyle())
  }

  private func cashDetailPanel(_ report: EstateCashReport?, selected: EstateCashPeriod?, loading: Bool) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        PanelTitle(title: L10n.text(showsCashBookings ? "Property journal" : "Cash flow by property"),
          subtitle: selected.map { yearly ? $0.interval : $0.title }) {
          Picker(L10n.text("View"), selection: $showsCashBookings) {
            Text(L10n.text("By property")).tag(false)
            Text(L10n.text("Bookings")).tag(true)
          }.labelsHidden().pickerStyle(.segmented).fixedSize()
        }.padding(WorkbenchStyle.panelInset)
        if showsCashBookings {
          cashBookingFilters
          if let selected { cashBookingTable(selected) }
        } else {
          cashPropertyTable(report, selected: selected, loading: loading)
        }
      }
    }
  }

  private func showCashBookings(for id: UUID?) {
    cashBookingProperty = id
    showsCashBookings = true
    showsAllCashBookings = false
    search = ""
  }

  private func cashPropertyTable(_ report: EstateCashReport?, selected: EstateCashPeriod?, loading: Bool) -> some View {
    let currency = document.baseCurrency
    let rows: [EstateTableRow] = selected.map { selected in
      scoped.map { property in
        let totals = report?.byProperty[property.id]?[selected.key] ?? nil
        return EstateTableRow(id: property.id, cells: [
          .init(text: property.name, label: estateValuationStage(property, at: selected.end)),
          .money(totals?.income, currency: currency), .money(totals?.expenses, currency: currency),
          .money(totals.map { $0.interest + $0.principal }, currency: currency), .money(totals?.net, currency: currency)
        ])
      }
    } ?? []
    return EstateTable(title: L10n.text("Cash flow by property"),
      headers: ["Property", "Income", "Operating costs", "Financing costs", "Running cash flow"].map { L10n.text($0) },
      rows: rows, financialColumns: [1, 2, 3, 4], open: { id in
        objectID = id
        switchPage(.inventory)
      }, actions: { id in
        AnyView(Button(L10n.text("Bookings")) { showCashBookings(for: id) }.estateActionStyle()
          .accessibilityLabel(L10n.text("Bookings for %@", scoped.first(where: { $0.id == id })?.name ?? "")))
      }, loading: loading, actionWidth: 90, embedded: true)
  }

  private var cashBookingFilters: some View {
    VStack(alignment: .leading, spacing: 8) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) { cashBookingScope; cashBookingSearch }
        VStack(alignment: .leading, spacing: 8) { cashBookingScope; cashBookingSearch }
      }
    }.padding([.horizontal, .bottom], WorkbenchStyle.panelInset)
  }

  private var cashBookingScope: some View {
    HStack {
      if objectID == nil && scoped.count > 1 {
        EstateChoice<UUID?>(title: L10n.text("Property"), symbol: "house", selection: $cashBookingProperty,
          values: [nil] + scoped.map { Optional($0.id) }) { id in
          scoped.first(where: { $0.id == id })?.name ?? L10n.text("All properties")
        }
      }
      EstateChoice<Bool>(title: L10n.text("Transaction type"), symbol: "line.3.horizontal.decrease",
        selection: $showsAllCashBookings, values: [false, true]) {
        L10n.text($0 ? "All property bookings" : "Cash flow bookings")
      }
    }
  }

  private var cashBookingSearch: some View {
    SearchField(placeholder: L10n.text("Search bookings…"), value: $search, maxWidth: .infinity)
      .disabled(hidden)
  }

  private func cashBookingTable(_ selected: EstateCashPeriod) -> some View {
    let ownerID = objectID ?? cashBookingProperty
    let properties = scoped.filter { ownerID == nil || $0.id == ownerID }
    let request = EstateRecordsRequest(report: .init(document: stamp, day: day, from: selected.start, propertyID: ownerID),
      section: .journal, end: selected.end, kind: nil, status: nil, query: WorkbenchFormat.trimmed(search),
      hidden: hidden, journalFilter: showsAllCashBookings ? .all : .operating)
    return EstateCalculatedReport(key: request, document: stamp, interval: "Cash flow bookings", calculate: { [document] in
      try request.result(properties: properties, document: document)
    }) { phase in
      if let error = phase.error {
        EstateReportError(message: error).padding(WorkbenchStyle.panelInset)
      } else {
        let rows = phase.value?.rows ?? []
        EstateTable(title: L10n.text("Property journal"),
          headers: ["Date", "Booking", "Status", "Amount"].map { L10n.text($0) },
          rows: rows.map(cashBookingRow), financialColumns: [3], actions: { id in
            guard let row = rows.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
            return AnyView(HStack(spacing: 8) {
              Button(L10n.text("Edit")) { open(row) }.estateActionStyle().disabled(hidden)
                .accessibilityLabel(L10n.text("Edit %@", row.entry.name))
              rowActions(row, includesEdit: false)
            })
          }, loading: phase.isLoading, emptyMessage: L10n.text("No bookings for this selection"),
          actionWidth: 114, embedded: true)
      }
    }
  }

  private func cashBookingRow(_ row: EstateRecord) -> EstateTableRow {
    let entry = row.entry
    let valid = entry.hasCurrentLink(in: document, currency: row.owner.currency)
    let label = [row.owner.name, row.relation?.name].compactMap { $0 }.joined(separator: " · ")
    return EstateTableRow(id: row.id, cells: [
      .init(text: WorkbenchFormat.dayLabel(entry.day), sortKey: entry.day),
      .init(text: entry.name, label: label),
      .init(text: L10n.text(entry.planned ? "Planned" : valid ? "Confirmed" : "Review payment link"),
        pill: valid && !entry.planned),
      .money(valid ? (entry.cashAmount ?? entry.reserveCashAmount) : nil, currency: row.owner.currency)
    ])
  }
}
