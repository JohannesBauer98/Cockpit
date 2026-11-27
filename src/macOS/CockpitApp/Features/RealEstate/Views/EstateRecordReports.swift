import AppCharts
import AppContracts
import AppKit
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

private struct EstateCashRequest: Hashable, Sendable {
  let records: EstateRecordsRequest
  let bucketLength: Int
  let byProperty: Bool
}

private struct EstateCashReport: Sendable {
  let total: RealEstateCashTotals?
  let buckets: [String: RealEstateCashTotals?]
  let byProperty: [UUID: RealEstateCashTotals?]
  let hasDrawdowns: Bool

  nonisolated init(rows: [EstateRecord], document: PortfolioDocument, request: EstateCashRequest) throws {
    let movements = rows.map { RealEstateMovement(entry: $0.entry, property: $0.owner) }
    total = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 0, includeReserves: request.byProperty)[""] ?? nil
    try Task.checkCancellation()
    buckets = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: request.bucketLength,
      includeReserves: request.byProperty)
    hasDrawdowns = movements.contains { $0.entry.kind == .draw && !$0.entry.planned }
    byProperty = try request.byProperty ? Dictionary(grouping: rows.filter { !$0.entry.planned }, by: { $0.owner.id }).mapValues { rows in
      try Task.checkCancellation()
      return RealEstateCashTotals.aggregate(rows.map { RealEstateMovement(entry: $0.entry, property: $0.owner) },
        in: document, bucketLength: 0, includeReserves: true)[""] ?? nil
    } : [:]
  }
}

extension EstateRecordsPage {
  func cashFlow(_ rows: [EstateRecord], showsTable: Bool, loading: Bool) -> some View {
    let bucketLength = yearly ? 4 : !showsTable && period == .month ? 10 : 7
    let request = EstateCashRequest(records: recordsRequest, bucketLength: bucketLength, byProperty: showsTable)
    return EstateCalculatedReport(key: request, document: stamp, interval: "Property cash flow", enabled: !loading,
      calculate: { [document] in try EstateCashReport(rows: rows, document: document, request: request) }) { phase in
      if let error = phase.error { EstateReportError(message: error) }
      else { cashFlowContent(rows, report: phase.value, request: request, loading: loading || phase.isLoading) }
    }
  }

  private func cashFlowContent(_ rows: [EstateRecord], report: EstateCashReport?, request: EstateCashRequest,
    loading: Bool
  ) -> some View {
    let total = report?.total
    let operating = total.flatMap { $0.hasOperatingPayments ? $0 : nil }
    let showsTable = request.byProperty
    let bucketLength = request.bucketLength
    let buckets = report?.buckets ?? [:]
    let dates = buckets.keys.sorted().map { cashBucketDay($0) }
    let chart = EstateTimeChart(title: L10n.text("Payment flows"),
      subtitle: reportInterval + " · " + L10n.text("Ownership share in portfolio currency"), currency: document.baseCurrency,
      points: cashPoints(buckets), style: .bars, shortDates: bucketLength == 10,
      incomplete: buckets.values.contains { $0 == nil },
      periods: showsTable ? .init(ends: dates, selected: cashBucket.map(cashBucketDay),
        monthly: !yearly, unavailable: Set(buckets.compactMap { $0.value == nil ? cashBucketDay($0.key) : nil }),
        select: { cashBucket = String($0.prefix(bucketLength)) }) : nil,
      loading: loading, loadingLegendItems: 3)
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if showsTable {
        HStack {
          metric("Income", operating?.income, "wallet.bifold", reportInterval, loading: loading)
          metric("Expenses", operating.map { $0.expenses + $0.interest + $0.principal }, "arrow.left.arrow.right", reportInterval, loading: loading)
          metric("Operating cash flow", operating?.net, "chart.line.uptrend.xyaxis", reportInterval, loading: loading)
          if report?.hasDrawdowns == true {
            metric("Loan drawdowns", total?.drawdowns, "building.columns", reportInterval)
          }
        }
        chart
        reportPanel(L10n.text("Cash flow reconciliation")) {
          valueLine("Operating cash flow", total?.net, document.baseCurrency, loading: loading)
          valueLine("Reserve movements", total?.reserveMovements, document.baseCurrency, loading: loading)
          valueLine("Cash flow after reserves", total.map { $0.net + $0.reserveMovements }, document.baseCurrency, loading: loading)
          Text(L10n.text("The annual property report uses the whole property and its original currency."))
            .font(.caption).foregroundStyle(.secondary)
          HStack {
            Button(RealEstatePlanningTab.annualCashFlow.title) {
              planningTab = .annualCashFlow
              switchPage(.planning)
            }.estateActionStyle()
            Button(L10n.text("Export annual cash flow…"), systemImage: "square.and.arrow.up") {
              let movements = rows.map { RealEstateMovement(entry: $0.entry, property: $0.owner) }
              let years = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 4, includeReserves: true)
              exportCashFlow(years)
            }.estateActionStyle().disabled(hidden || loading || rows.isEmpty)
          }
          if let exportError { Label(exportError, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) }
        }
        if let cashBucket, cashBucket.count == bucketLength, buckets.keys.contains(cashBucket) {
          let bookings = rows.filter { !$0.entry.planned && $0.entry.day.hasPrefix(cashBucket) }
          reportPanel(L10n.text("Recorded payments") + " · " + cashBucket) {
            ForEach(bookings) { row in
              HStack {
                Button(row.entry.name) { open(row) }.estateActionStyle().disabled(hidden)
                Spacer()
                FinancialValue(estateMoney(row.entry.cashAmount ?? row.entry.reserveCashAmount, row.owner.currency))
              }
            }
          }
        }
        let cashRows = scoped.compactMap { property -> EstateTableRow? in
          guard let amounts = report?.byProperty[property.id] else { return nil }
          let operating = amounts.flatMap { $0.hasOperatingPayments ? $0 : nil }
          let currency = document.baseCurrency
          return EstateTableRow(id: property.id, cells: [.init(text: property.name),
            .money(operating?.income, currency: currency), .money(operating.map { -$0.expenses }, currency: currency),
            .money(operating.map { -$0.interest }, currency: currency),
            .money(operating.map { -$0.principal }, currency: currency),
            .money(amounts?.drawdowns, currency: currency), .money(operating?.net, currency: currency)])
        }
        EstateTable(title: L10n.text("Cash flow by property"),
          headers: ["Property", "Income", "Operating costs", "Interest", "Principal", "Loan drawdowns", "Operating cash flow"].map {
            L10n.text($0)
          },
          rows: cashRows, financialColumns: [1, 2, 3, 4, 5, 6], open: { id in
            objectID = id
            switchPage(.inventory)
          }, loading: loading)
      } else {
        WorkbenchColumns(minimumPrimaryWidth: 445, secondaryWidth: 295, equalHeights: true) {
          chart
          reportPanel(L10n.text("Current view"), subtitle: reportInterval) {
            valueLine("Income", operating?.income, document.baseCurrency, loading: loading)
            valueLine("Expenses", operating.map { -($0.expenses + $0.interest + $0.principal) }, document.baseCurrency, loading: loading)
            valueLine("Operating cash flow", operating?.net, document.baseCurrency, loading: loading)
            if report?.hasDrawdowns == true {
              valueLine("Loan drawdowns", total?.drawdowns, document.baseCurrency)
            }
            Button(L10n.text("Open cash flow")) { switchPage(.cashFlow) }
          }
        }
      }
    }
  }

  private func cashPoints(_ buckets: [String: RealEstateCashTotals?]) -> [EstatePoint] {
    buckets.sorted { $0.key < $1.key }.flatMap { key, bucket in
      guard let bucket else { return [EstatePoint]() }
      return estatePoints(day: cashBucketDay(key), values: [
        (L10n.text("Income"), bucket.hasOperatingPayments ? bucket.income : nil),
        (L10n.text("Expenses"), bucket.hasOperatingPayments ? -(bucket.expenses + bucket.interest + bucket.principal) : nil),
        (L10n.text("Operating cash flow"), bucket.hasOperatingPayments ? bucket.net : nil),
        (L10n.text("Loan drawdowns"), bucket.drawdowns)
      ])
    }
  }

  private func cashBucketDay(_ key: String) -> String {
    key.count == 4 ? key + "-01-01" : key.count == 7 ? key + "-01" : key
  }

  private func exportCashFlow(_ years: [String: RealEstateCashTotals?]) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = L10n.text("Annual cash flow") + ".csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try estateCashFlowCSV(years, currency: document.baseCurrency).write(to: url, atomically: true, encoding: .utf8)
      exportError = nil
    } catch {
      exportError = error.localizedDescription
    }
  }

  private var reportInterval: String {
    start == "0001-01-01" ? L10n.text("Through %@", WorkbenchFormat.dayLabel(end))
      : WorkbenchFormat.dayLabel(start) + " – " + WorkbenchFormat.dayLabel(end)
  }

  @ViewBuilder func unitsReport(_ rows: [EstateRecord], loading: Bool) -> some View {
    let listed = (kind == .maintenance ? scoped.flatMap { owner in
      owner.entries.filter { $0.kind == .unit }.map { EstateRecord(owner: owner, entry: $0) }
    } : rows).filter { $0.entry.kind == .unit &&
      ($0.owner.belongsToHoldings(at: day) || $0.owner.status == .planning) }
    let units = listed.filter { !$0.entry.planned && $0.entry.day <= day }
    let planned = listed.filter { $0.owner.unitUse($0.entry, at: day) == "planned" }
    let upcoming = listed.filter { $0.owner.unitUse($0.entry, at: day) == "upcoming" }
    let rented = units.filter { $0.owner.unitUse($0.entry, at: day) == "rented" }
    let maintenance = (kind == .maintenance ? rows : scoped.flatMap { owner in
      owner.entries.filter { $0.kind == .maintenance }.map { EstateRecord(owner: owner, entry: $0) }
    }).filter { $0.entry.values["status"] != "completed" }
    let overdue = maintenance.filter { ($0.entry.values["until"] ?? $0.entry.day) < day }
    let measured = Dictionary(grouping: listed) { $0.owner.unitUse($0.entry, at: day) }
    let area = ["rented", "vacant", "owner", "unknown", "planned", "upcoming"].compactMap { key -> EstateBreakdownChart.Row? in
      let values = (measured[key] ?? []).compactMap { $0.entry.number("area") }
      guard !values.isEmpty else { return nil }
      return .init(id: key, name: statusLabel(key), first: values.reduce(0, +), second: 0)
    }
    HStack {
      let unitsLoading = loading && kind != .maintenance
      if unitsLoading || !units.isEmpty || (planned.isEmpty && upcoming.isEmpty) {
        countMetric("Active units", units.count, "building.2", loading: unitsLoading)
      }
      if !planned.isEmpty { countMetric("Planned units", planned.count, "building.2.crop.circle") }
      if !upcoming.isEmpty { countMetric("Upcoming units", upcoming.count, "calendar") }
      if unitsLoading || !units.isEmpty { countMetric("Rented", rented.count, "key", loading: unitsLoading) }
      countMetric("Open maintenance", maintenance.count, "wrench.and.screwdriver", loading: loading && kind == .maintenance)
    }
    WorkbenchColumns(minimumPrimaryWidth: 410, secondaryWidth: 310, equalHeights: true) {
      EstateBreakdownChart(title: L10n.text("Use by floor area"),
        subtitle: L10n.text("Units with recorded floor area"), firstLabel: L10n.text("Area (m²)"),
        unit: "area", rows: area, loading: loading && kind != .maintenance)
      reportPanel(L10n.text("Upcoming maintenance")) {
        if loading && kind == .maintenance {
          EstatePendingValues(["Maintenance", "Due date"])
        } else if maintenance.isEmpty {
          Text(L10n.text("No open maintenance")).foregroundStyle(.secondary)
        }
        if !overdue.isEmpty {
          Label(L10n.text("%lld overdue maintenance items", overdue.count), systemImage: "clock.badge.exclamationmark")
            .foregroundStyle(WorkbenchStyle.gold)
        }
        ForEach(maintenance.sorted { $0.entry.day < $1.entry.day }.prefix(3)) { row in
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Button(row.entry.name) { open(row) }.estateActionStyle().disabled(hidden)
              Spacer()
              Text(WorkbenchFormat.dayLabel(row.entry.values["until"] ?? row.entry.day)).foregroundStyle(.secondary)
            }
            if let unit = row.relation { Text(unit.name).font(.caption).foregroundStyle(.secondary) }
            valueLine("Budget", row.entry.number("amount"), row.owner.currency)
            if let expense = row.reference("expenseID") {
              valueLine("Paid", expense.number("amount"), row.owner.currency)
              Button(RealEstateKind.expense.title) { open(EstateRecord(owner: row.owner, entry: expense)) }
                .estateActionStyle().disabled(hidden)
            }
          }
        }
        if kind != .maintenance {
          Button(L10n.text("Open maintenance")) { kind = .maintenance; status = nil }
        }
        if let unit = planned.first(where: { $0.entry.planned }) {
          Divider()
          LabeledContent(L10n.text("Planned unit"), value: unit.entry.name)
          Button(L10n.text("Activate unit")) { activateUnit(unit) }.disabled(hidden)
        }
      }
    }
  }

  @ViewBuilder func rentalReport(_ rows: [EstateRecord], loading: Bool) -> some View {
    let currentMonths = (0..<6).reversed().compactMap { offset -> String? in
      guard let endDate = WorkbenchFormat.day(end),
        let start = WorkbenchFormat.calendar.date(byAdding: .month, value: -offset, to: endDate)
      else { return nil }
      return String(WorkbenchFormat.iso(start).prefix(7))
    }
    let request = recordsRequest
    let cutoff = min(day, end)
    let filtered = !search.isEmpty || status != nil
    let scope = scoped
    EstateCalculatedReport(key: request, document: stamp, interval: "Property rent receivables", enabled: !loading,
      calculate: { [document] in
        let visibleIDs = Set(rows.map(\.id))
        return try Dictionary(uniqueKeysWithValues: currentMonths.map { month in
          try Task.checkCancellation()
          return (month, scope.flatMap { property in
            RealEstateRentPosition.monthly(month, through: cutoff, property: property, in: document)
              .filter { !filtered || visibleIDs.contains($0.lease.id) }.map { (property, $0) }
          })
        })
      }) { phase in
        if let error = phase.error { EstateReportError(message: error) }
        else { rentalContent(phase.value ?? [:], months: currentMonths, loading: loading || phase.isLoading) }
      }
  }

  @ViewBuilder private func rentalContent(_ schedules: [String: [(RealEstateProperty, RealEstateRentPosition)]],
    months: [String], loading: Bool
  ) -> some View {
    let current = schedules[monthOfReport] ?? []
    let schedule = rentalTotals(current, at: end)
    let assumptions = rentalAssumptions
    let plannedRent = convertedTotal(assumptions.map { row in
      (row.owner, row.entry.number("amount").map { $0 + (row.entry.number("parking") ?? 0) })
    }, at: end)
    let points = months.flatMap { month -> [EstatePoint] in
      let totals = rentalTotals(schedules[month] ?? [], at: min(end, month + "-01"))
      guard totals.due != nil else { return [] }
      return estatePoints(day: month + "-01", values: [(L10n.text("Scheduled rent"), totals.due),
        (L10n.text("Received"), totals.paid)])
    }
    HStack {
      metric("Scheduled rent", schedule.due, "calendar", monthOfReport, loading: loading)
      metric("Received", schedule.paid, "wallet.bifold", monthOfReport, loading: loading)
      metric("Remaining", schedule.open, "clock", monthOfReport, loading: loading)
      if !assumptions.isEmpty {
        metric("Planned monthly rent", plannedRent, "key", L10n.text("Base rent and parking"))
      }
    }
    let accounts = EstateTable(title: L10n.text("Monthly rent receivables"), subtitle: monthOfReport,
      headers: ["Lease", "Property", "Due date", "Scheduled rent", "Received", "Remaining", "Rent credit"].map { L10n.text($0) },
      rows: current.map { owner, rent in
        EstateTableRow(id: rent.lease.id, cells: [.init(text: rent.lease.name), .init(text: owner.name),
          .init(text: WorkbenchFormat.dayLabel(rent.dueOn)), .money(rent.scheduled, currency: owner.currency),
          .money(rent.received, currency: owner.currency), .money(rent.remaining, currency: owner.currency),
          .money(rent.credit, currency: owner.currency)])
      }, financialColumns: [3, 4, 5, 6],
      actions: { id in
        if let (owner, rent) = current.first(where: { $0.1.lease.id == id }) {
          return AnyView(Button(L10n.text("Record rent payment")) {
            var values = ["period": monthOfReport]
            if rent.received == 0 {
              values["amount"] = NSDecimalNumber(decimal: rent.baseRent).stringValue
              values["parking"] = NSDecimalNumber(decimal: rent.parking).stringValue
              values["utilities"] = NSDecimalNumber(decimal: rent.utilities).stringValue
            }
            let draft = RealEstateEntry(kind: .rent, name: RealEstateKind.rent.title, day: min(day, end),
              values: values, relatedID: rent.lease.id)
            open(EstateRecord(owner: owner, entry: draft))
          }.estateActionStyle().disabled(hidden || (rent.remaining ?? 0) <= 0))
        }
        return AnyView(EmptyView())
      }, loading: loading)
    WorkbenchColumns(minimumPrimaryWidth: 430, secondaryWidth: 295, equalHeights: true) {
      EstateTimeChart(title: L10n.text("Rent due and received"),
        subtitle: L10n.text("Contract amounts include partial months and dated rent changes."),
        currency: document.baseCurrency, points: points, style: .bars,
        incomplete: !current.isEmpty && (schedule.due == nil || schedule.paid == nil),
        loading: loading, loadingLegendItems: 2)
      reportPanel(L10n.text("Rental overview"), subtitle: monthOfReport) {
        valueLine("Scheduled rent", schedule.due, document.baseCurrency, loading: loading)
        valueLine("Received", schedule.paid, document.baseCurrency, loading: loading)
        let open = current.filter { ($0.1.remaining ?? 0) > 0 && $0.1.dueOn <= min(day, end) }
        estateValueLine("Open receivables", open.count.formatted(), loading: loading)
        let active = current.filter { $0.1.lease.effectiveStatus(at: min(day, end)) == .active }
        estateValueLine("Active leases", active.count.formatted(), loading: loading)
      }
    }
    if !assumptions.isEmpty { rentalPlanPanel(assumptions) }
    if let owner = scoped.first, scoped.count == 1, owner.usesNativePlanning {
      projectionReport(owner, horizon: 10) { phase in
        let annual = phase.value?.years.flatMap { estatePoints(day: $0.end, values: [
          (L10n.text("Effective rent"), $0.rent), (L10n.text("Operating costs and reserves"), $0.operatingCosts + $0.reserves)
        ]) } ?? []
        EstateTimeChart(title: L10n.text("Rent and running costs"),
          subtitle: L10n.text("Effective rent after vacancy and the owner's share of costs."),
          currency: owner.currency, points: annual, style: .bars, yearDates: true,
          loading: phase.isLoading, failure: phase.error, loadingLegendItems: 2)
      }
    }
    accounts
  }

  private var rentalAssumptions: [EstateRecord] {
    guard kind == nil && status == nil else { return [] }
    return scoped.compactMap { owner in
      guard owner.status == .owned || owner.status == .planning else { return nil }
      let query = WorkbenchFormat.trimmed(search)
      let plans = owner.entries.filter { $0.kind == .rentPlan }
      guard let plan = plans.filter({ $0.day <= end }).max(by: { $0.day < $1.day })
        ?? plans.min(by: { $0.day < $1.day }),
        query.isEmpty || owner.name.localizedCaseInsensitiveContains(query) ||
          plan.name.localizedCaseInsensitiveContains(query)
      else { return nil }
      return EstateRecord(owner: owner, entry: plan)
    }
  }

  private func rentalPlanPanel(_ rows: [EstateRecord]) -> some View {
    reportPanel(L10n.text("Rent assumptions")) {
      ForEach(rows) { row in
        HStack {
          VStack(alignment: .leading, spacing: 5) {
            Text(row.owner.name).font(.subheadline.weight(.semibold))
            valueLine("Base rent", row.entry.number("amount"), row.owner.currency)
            valueLine("Parking rent", row.entry.number("parking"), row.owner.currency)
            let assumptions = row.owner.withNativePlanningInputs.entries.first { $0.id == row.entry.id } ?? row.entry
            valueLine("Annual recoverable costs", assumptions.number("recoverableAnnual"), row.owner.currency)
            valueLine("Annual owner costs", assumptions.number("operatingAnnual"), row.owner.currency)
            valueLine("Annual reserve contributions", assumptions.number("reservesAnnual"), row.owner.currency)
            LabeledContent(L10n.text("Start date"), value: WorkbenchFormat.dayLabel(row.entry.day))
          }
          Spacer()
          Button(L10n.text("Edit assumptions")) { open(row) }.disabled(hidden)
          Button(RealEstateKind.lease.addTitle) { createLease(row) }.disabled(hidden)
        }
      }
    }
  }

  private func rentalTotals(_ rows: [(RealEstateProperty, RealEstateRentPosition)], at day: String)
    -> (due: Decimal?, paid: Decimal?, open: Decimal?) {
    guard !rows.isEmpty else { return (nil, nil, nil) }
    let fx = try? PortfolioFX(document)
    func sum(_ value: (RealEstateRentPosition) -> Decimal?) -> Decimal? {
      var total: Decimal = 0
      for (owner, row) in rows {
        guard let amount = value(row) else { return nil }
        if owner.currency == document.baseCurrency { total += amount }
        else {
          guard let converted = try? fx?.convert(NSDecimalNumber(decimal: amount).stringValue,
            from: owner.currency, to: document.baseCurrency, date: day),
            let number = WorkbenchFormat.decimal(converted)
          else { return nil }
          total += number
        }
      }
      return total
    }
    return (sum { $0.scheduled }, sum { $0.received }, sum { $0.remaining })
  }

  func financingReport() -> some View {
    let key = reportKey
    let phase = previewsLoading ? .loading : financingLoader.phase(for: key)
    let properties = scoped
    let report = phase.value?.debt
    let current = report?.current
    let payments = phase.value?.payments
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      HStack {
        metric("Loan commitments", report?.commitments, "building.columns", WorkbenchFormat.dayLabel(day), loading: phase.isLoading)
        metric("Confirmed outstanding debt", current?.total ?? current?.confirmedSubtotal, "chart.line.uptrend.xyaxis",
          report.map(financingBalanceDetail) ?? L10n.text("Confirmed balances"), loading: phase.isLoading)
        metric("Remaining credit", report?.remainingCredit, "arrow.down.to.line",
          L10n.text(report != nil && report?.remainingCredit == nil ? "Commitment or draw history unavailable" : "Based on recorded disbursements"),
          loading: phase.isLoading)
      }
      HStack {
        metric("Interest paid", payments?.interest, "percent", month, loading: phase.isLoading)
        metric("Principal paid", payments?.principal, "arrow.left.arrow.right", month, loading: phase.isLoading)
      }
      WorkbenchColumns(minimumPrimaryWidth: 335, secondaryWidth: 335, spacing: WorkbenchStyle.pageSpacing,
        equalHeights: true, equalWidths: true) {
        financingHistoryChart(phase)
        if let owner = properties.first, properties.count == 1, owner.entries.contains(where: { $0.kind == .loan }) {
          projectionReport(owner, horizon: 30) { forecast in
            financingForecastChart(owner, phase: forecast)
          }
        } else {
          EstateTimeChart(title: L10n.text("Calculated debt by loan"), subtitle: L10n.text("Forecast at each year end"),
            currency: document.baseCurrency, points: [], periods: .init(ends: [], selected: nil, select: { _ in }),
            fillsHeight: true,
            emptyTitle: L10n.text(properties.count > 1 ? "Select a property for its loan forecast" : "No loan agreements"))
        }
      }
      EstateLoanContracts(phase: phase, currency: document.baseCurrency, showProperty: properties.count > 1,
        open: open, add: add, confirmLoan: confirmLoan, confirmBalance: confirmBalance)
      if let report { financingBalanceIssues(report) }
    }
    .task(id: key) { [document] in
      await financingLoader.load(key, document: key.document, interval: "Financing balances") {
        try EstateFinancingValues(properties: properties, document: document, at: key.day)
      }
    }
  }

  private func financingHistoryChart(_ phase: EstateReportPhase<EstateFinancingValues>) -> some View {
    let report = phase.value?.debt
    let total = L10n.text("Total outstanding debt")
    let loans = report.map { financingSeries($0.loans.map { ($0.entry, $0.property.name) }, reserving: total) } ?? []
    let names = loans.map { $0.name } + (loans.count == 1 ? [] : [total])
    return EstateTimeChart(title: L10n.text("Outstanding debt history"),
      subtitle: L10n.text("Confirmed balances and capital movements"),
      currency: document.baseCurrency, points: report.map { financingHistory($0, loans: loans, total: total) } ?? [],
      style: .step, shortDates: true,
      incomplete: report.map { $0.current.total == nil && (!$0.loans.isEmpty || !$0.missingLoans.isEmpty) } ?? false,
      loading: phase.isLoading, failure: phase.error, loadingLegendItems: 3,
      seriesOrder: names, fillsHeight: true, overlaysHistoryInspection: true)
  }

  private func financingBalanceDetail(_ report: RealEstateFinancingReport) -> String {
    if report.current.total != nil { return WorkbenchFormat.dayLabel(day) }
    if report.current.confirmedSubtotal != nil { return L10n.text("Subtotal · some balances are unavailable") }
    return L10n.text("Loan balance unavailable")
  }

  @ViewBuilder private func financingBalanceIssues(_ report: RealEstateFinancingReport) -> some View {
    if !report.missingBalances.isEmpty || !report.missingLoans.isEmpty || report.hasMissingExchangeRates {
      reportPanel(L10n.text("Outstanding debt data missing")) {
        ForEach(report.missingBalances) { loan in
          VStack(alignment: .leading, spacing: 4) {
            Label(loan.entry.name, systemImage: "exclamationmark.triangle")
            if scoped.count > 1 { Text(loan.property.name).font(.caption).foregroundStyle(.secondary) }
            Button(RealEstateKind.balance.addTitle) {
              confirmBalance(EstateRecord(owner: loan.property, entry: loan.entry))
            }
            .estateActionStyle().disabled(hidden)
            .accessibilityHint(loan.entry.name)
          }
        }
        ForEach(report.missingLoans) { property in
          Text(property.name)
          Button(RealEstateKind.loan.addTitle) { add(.loan, property, nil) }.estateActionStyle().disabled(hidden)
        }
        if report.hasMissingExchangeRates {
          Text(L10n.text("Missing exchange rate for one or more loan balances.")).foregroundStyle(.secondary)
        }
      }
    }
  }

  private func financingSeries(_ loans: [(RealEstateEntry, String?)], reserving reservedName: String? = nil)
    -> [(id: UUID, name: String)]
  {
    var used = Set([reservedName].compactMap { $0 })
    let grouped = Dictionary(grouping: loans) { $0.0.name }
    return loans.map { loan, property in
      let name = (grouped[loan.name]?.count ?? 0) > 1 ? property.map { $0 + " · " + loan.name } ?? loan.name : loan.name
      var label = name
      var suffix = 1
      while !used.insert(label).inserted {
        suffix += 1
        label = "\(name) (\(suffix))"
      }
      return (loan.id, label)
    }
  }

  private func financingHistory(_ report: RealEstateFinancingReport, loans: [(id: UUID, name: String)], total: String)
    -> [EstatePoint]
  {
    var segments: [String: Int] = [:]
    return report.history.flatMap { point in
      var values = loans.map { ($0.name, point.byLoan[$0.id]) }
      if loans.count != 1 { values.append((total, point.total)) }
      return values.flatMap { label, value in
        if value == nil { segments[label, default: 0] += 1 }
        return estatePoints(day: point.day, values: [(label, value)], segment: segments[label, default: 0])
      }
    }
  }

  private func financingForecastChart(_ owner: RealEstateProperty, phase: EstateReportPhase<RealEstateProjection>) -> some View {
    let loans = financingSeries(owner.entries.filter { $0.kind == .loan }.map { ($0, nil) },
      reserving: L10n.text("Total outstanding debt"))
    let years = Array((phase.value?.years ?? []).prefix(20))
    let points = loans.flatMap { loan -> [EstatePoint] in
      var segment = 0
      return years.flatMap { year in
        guard let amount = year.months.last?.loanBalances[loan.id] else {
          segment += 1
          return [EstatePoint]()
        }
        return estatePoints(day: year.end, values: [(loan.name, amount)], segment: segment)
      }
    }
    let unavailable = Set(years.filter { $0.debt == nil }.map(\.end))
    let gapLegend = years.firstIndex { unavailable.contains($0.end) }.map { index in
      if index > 0 && years[index...].allSatisfy({ unavailable.contains($0.end) }) {
        return L10n.text("Open from %@", String(years[index].end.prefix(4)))
      }
      return L10n.text("Some values are unavailable")
    }
    return EstateTimeChart(title: L10n.text("Calculated debt by loan"),
      subtitle: L10n.text("Forecast at each year end"), currency: owner.currency, points: points, yearDates: true,
      periods: .init(ends: years.map(\.end), selected: nil, series: loans.map { $0.name },
        unavailable: unavailable, gapLegend: gapLegend, select: { _ in }),
      loading: phase.isLoading, failure: phase.error, fillsHeight: true)
  }

  private func convertedTotal(_ amounts: [(RealEstateProperty, Decimal?)], at day: String) -> Decimal? {
    guard !amounts.isEmpty else { return nil }
    let fx = try? PortfolioFX(document)
    var total: Decimal = 0
    for (property, amount) in amounts {
      guard let amount else { return nil }
      if property.currency == document.baseCurrency { total += amount }
      else {
        guard let raw = try? fx?.convert(NSDecimalNumber(decimal: amount).stringValue,
          from: property.currency, to: document.baseCurrency, date: day),
          let converted = WorkbenchFormat.decimal(raw) else { return nil }
        total += converted
      }
    }
    return total
  }

  @ViewBuilder func constructionReport(_ rows: [EstateRecord], installments: EstateConstructionInstallments?,
    bookings: [String: EstateConstructionBookings], loading: Bool
  ) -> some View {
    if let property = scoped.first, scoped.count == 1 {
      let lastScheduled = property.entries.lazy.filter { $0.kind == .milestone || ($0.kind == .draw && $0.planned) }
        .map(\.day).max()
      let lastBooking = bookings.values.lazy.flatMap { $0.records }.map { $0.entry.day }.max()
      let boundary = [lastScheduled, lastBooking, property.plannedConstructionEnd].compactMap { $0 }.max() ?? day
      if property.usesNativePlanning {
        let year = Int(day.prefix(4)) ?? 0
        let endYear = Int(boundary.prefix(4)) ?? year
        let request = EstateProjectionRequest(report: .init(document: stamp, day: day, propertyID: property.id),
          horizon: max(2, endYear - year + 1))
        EstateCalculatedReport(key: request, document: stamp, interval: "Construction forecast",
          enabled: !previewsLoading && !previewsProjectionLoading, calculate: { [document] in
            try EstateConstructionProjection(property: property, document: document, request: request)
          }) { projection in
          constructionContent(rows, property: property, installments: installments, bookings: bookings,
            boundary: boundary, projection: projection, loading: loading)
        }
      } else {
        constructionContent(rows, property: property, installments: installments, bookings: bookings,
          boundary: boundary, projection: .loaded(.init(months: [], interestPlan: nil)), loading: loading)
      }
    } else if !rows.isEmpty {
      reportPanel(L10n.text("Cumulative drawdowns")) {
        Text(L10n.text("Choose a project to view its drawdown schedule."))
      }
    }
  }

  private func projectionReport<Content: View>(_ property: RealEstateProperty, horizon: Int,
    @ViewBuilder content: (EstateReportPhase<RealEstateProjection>) -> Content
  ) -> some View {
    let key = EstateReportKey(document: stamp, day: day, propertyID: property.id)
    return Group { content(previewsLoading || previewsProjectionLoading ? .loading : projectionLoader.phase(for: key)) }
      .task(id: key) { [document] in
        await projectionLoader.load(key, document: key.document, interval: "Property section forecast") {
          property.projection(in: document, at: key.day, horizon: horizon)
        }
      }
  }

  @ViewBuilder private func constructionContent(_ rows: [EstateRecord], property: RealEstateProperty,
    installments: EstateConstructionInstallments?, bookings: [String: EstateConstructionBookings],
    boundary: String, projection: EstateReportPhase<EstateConstructionProjection>, loading: Bool
  ) -> some View {
    let milestones = rows.filter { $0.entry.kind == .milestone }
    let planRows = milestones.isEmpty
      ? rows.filter { $0.entry.kind == .draw && $0.entry.planned }
      : milestones.filter { $0.entry.planned }
    let draws = rows.filter { $0.entry.kind == .draw && !$0.entry.planned && $0.entry.day <= day }
    let pending = rows.filter { $0.entry.kind == .draw && $0.entry.planned && $0.entry.day <= day }
    let dates = Set((planRows + draws).map(\.entry.day) + [day] +
      (property.plannedConstructionEnd.map { [$0] } ?? [])).sorted()
    let installmentAmounts = (installments?.rows ?? []).reduce(into: [UUID: Decimal]()) { amounts, row in
      amounts[row.id] = row.amounts.expected
    }
    let plan = cumulative(planRows, on: dates, title: L10n.text("Planned"), property: property,
      installmentAmounts: installmentAmounts)
    let actual = cumulative(draws, on: dates.filter { $0 <= day }, title: L10n.text("Confirmed"), property: property)
    let loans = property.entries.filter { $0.kind == .loan }
    let commitments = loans.compactMap { $0.number("amount") }
    let commitment = !commitments.isEmpty && commitments.count == loans.count
      ? commitments.reduce(0, +) : nil
    let conflicts = milestones.filter { row in row.entry.planned &&
      (property.plannedConstructionEnd.map { row.entry.day > $0 } ?? false) }
    let interest = rows.filter { $0.entry.kind == .constructionInterest }
    let drawdownDetail = if loading || !draws.isEmpty {
      WorkbenchFormat.dayLabel(day)
    } else {
      L10n.text(pending.isEmpty ? "No confirmed drawdown" : "Disbursements awaiting confirmation")
    }
    HStack {
      MetricCard(title: L10n.text("Loan commitments"), value: estateMoney(commitment, property.currency),
        detail: L10n.text("Loan"), symbol: "building.columns")
      MetricCard(title: L10n.text("Confirmed drawdowns"),
        value: estateMoney(actual.incomplete ? nil : actual.points.last?.value, property.currency),
        detail: drawdownDetail, symbol: "clock", isLoading: loading)
      countMetric("Construction milestones", milestones.count, "flag", loading: loading)
    }
    if pending.count == 1, let row = pending.first {
      Button(L10n.text("Confirm disbursement"), systemImage: "checkmark.circle") { confirmDrawdown(row) }
        .estateActionStyle().disabled(hidden)
    }
    EstateConstructionInstallmentPanel(report: installments, currency: property.currency, loading: loading) { milestone in
      recordInstallmentPayment(EstateRecord(owner: property, entry: milestone))
    }.id(property.id)
    let lastMonth = String(boundary.prefix(7))
    let schedule = (projection.value?.months ?? []).filter { String($0.end.prefix(7)) <= lastMonth }
    EstateConstructionFundingReport(months: EstateConstructionFundingMonth.months(plan: schedule, bookings: bookings),
      currency: property.currency, loading: loading || projection.isLoading,
      failure: projection.error, selectedMonth: $constructionMonth, open: open)
      .id(property.id)
    let purchasePrice = projection.value?.purchasePrice
    let reference = purchasePrice.flatMap { amount in
      amount > 0 ? EstateTimeChart.ReferenceLine(title: L10n.text("Purchase price"), amount: amount) : nil
    }
    EstateTimeChart(title: L10n.text("Cumulative drawdowns"),
      subtitle: L10n.text("Planned milestones and confirmed disbursements"), currency: property.currency,
      points: plan.points + actual.points, style: .step,
      incomplete: plan.incomplete || actual.incomplete, loading: loading, loadingLegendItems: 2,
      referenceLine: reference)
    reportPanel(L10n.text("Construction interest"), subtitle: L10n.text("Reporting year %@", String(day.prefix(4)))) {
      constructionInterest(interest, property: property, projection: projection, loading: loading)
      if let completion = property.plannedConstructionEnd {
        Divider()
        LabeledContent(L10n.text("Planned completion"), value: WorkbenchFormat.dayLabel(completion))
      }
      Button(L10n.text("Record construction interest"), systemImage: "plus") { add(.constructionInterest, property, nil) }
        .cockpitProminentButtonStyle().disabled(hidden)
      if let first = milestones.first(where: { $0.entry.planned }) {
        Button(L10n.text("Edit payment schedule"), systemImage: "pencil") { open(first) }
          .estateActionStyle().disabled(hidden)
      }
      if !conflicts.isEmpty {
        Label(L10n.text("A milestone is scheduled after the planned completion date."),
          systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
        ForEach(conflicts) { row in
          Button {
            open(row)
          } label: {
            Label(row.entry.name + " · " + WorkbenchFormat.dayLabel(row.entry.day), systemImage: "pencil")
          }.estateActionStyle().disabled(hidden)
        }
      }
    }
  }

  private func constructionInterest(_ rows: [EstateRecord], property: RealEstateProperty,
    projection: EstateReportPhase<EstateConstructionProjection>, loading: Bool
  ) -> some View {
    let year = String(day.prefix(4))
    let planned = rows.filter { $0.entry.planned && $0.entry.day.hasPrefix(year) }
    let actual = rows.filter { !$0.entry.planned && $0.entry.day.hasPrefix(year) && $0.entry.day <= day }
    let usesProjection = property.usesNativePlanning && status != "confirmed" && search.isEmpty && kind == nil
    return EstateConstructionInterestSummary(planned: planned, actual: actual, document: document, currency: property.currency,
      day: day, usesProjection: usesProjection, forecast: projection.value?.interestPlan, loading: loading,
      forecastLoading: usesProjection && projection.isLoading, open: open)
  }

  private func cumulative(_ rows: [EstateRecord], on dates: [String], title: String,
    property: RealEstateProperty, installmentAmounts: [UUID: Decimal] = [:]
  ) -> (points: [EstatePoint], incomplete: Bool) {
    let grouped = Dictionary(grouping: rows) { $0.entry.day }
    var cumulative: Decimal = 0
    var result: [EstatePoint] = []
    for date in dates {
      let bucket = grouped[date] ?? []
      if bucket.isEmpty && result.isEmpty { continue }
      guard let amount = drawdownTotal(bucket, currency: property.currency, installmentAmounts: installmentAmounts)
      else { return (result, true) }
      cumulative += amount
      result += estatePoints(day: date, values: [(title, cumulative)])
    }
    return (result, false)
  }

  private func drawdownTotal(_ rows: [EstateRecord], currency: String, installmentAmounts: [UUID: Decimal]) -> Decimal? {
    var result: Decimal = 0
    for row in rows {
      guard let amount = row.entry.number("amount") ?? installmentAmounts[row.id],
        row.entry.hasCurrentLink(in: document, currency: currency)
      else { return nil }
      result += amount
    }
    return result
  }

  func valuationsReport(_ rows: [EstateRecord], loading: Bool) -> some View {
    let request = recordsRequest
    let phase = valuationLoader.phase(for: request)
    let properties = scoped
    let planned = scoped.count == 1 ? rows.filter { $0.entry.planned } : []
    let expected = planned.flatMap { row in
      let amount = convertedTotal([(row.owner, row.entry.number("amount").map { $0 * row.owner.fraction })], at: row.entry.day)
      return estatePoints(day: row.entry.day, values: [(L10n.text("Planned valuation"), amount)])
    }
    let history = phase.value.map { estateHistoryPoints($0, valueOnly: true) } ?? []
    return VStack(alignment: .leading, spacing: 10) {
      if let property = scoped.count == 1 ? scoped.first : nil,
        let latest = property.confirmed(.valuation, through: end).last {
        reportPanel(L10n.text("Latest confirmed valuation"), subtitle: WorkbenchFormat.dayLabel(latest.day)) {
          valueLine("Full market value", latest.number("amount"), property.currency)
          Text(latest.values["source"] ?? latest.name).font(.caption).foregroundStyle(.secondary)
          Button(L10n.text("Edit valuation")) { open(EstateRecord(owner: property, entry: latest)) }
            .estateActionStyle().disabled(hidden)
        }
      }
      EstateTimeChart(title: L10n.text("Market value history"), subtitle: reportInterval,
      currency: document.baseCurrency, points: history + expected,
      style: .step, loading: loading || phase.isLoading, failure: phase.error)
    }
      .task(id: loading ? nil : request) { [document] in
        guard !loading else { return }
        await valuationLoader.load(request, document: request.report.document, interval: "Valuation history") {
          var input = document
          let start = request.report.from == "0001-01-01" ? nil : request.report.from
          let ids = Set(rows.filter { !$0.entry.planned }.map(\.id))
          input.realEstate = properties.map { property in
            guard !request.query.isEmpty || request.status != nil else { return property }
            var copy = property
            copy.entries.removeAll { $0.kind == .valuation && !ids.contains($0.id) }
            return copy
          }
          return try RealEstateHoldingsHistory(document: input, through: request.end, from: start, valueOnly: true)
        }
      }
  }

  func documentSection(_ rows: [EstateRecord], loading: Bool) -> some View {
    let table = EstateTable(title: L10n.text("Documents"),
      subtitle: L10n.text("Local documents must be copied separately when restoring on another Mac."),
      headers: ["File", "Property", "Category", "Date", "Related record", "Status"].map { L10n.text($0) },
      rows: rows.map { row in
        EstateTableRow(id: row.id, cells: [.init(text: fileTitle(row.entry) ?? row.entry.name, sensitive: true),
          .init(text: row.owner.name), .init(text: row.entry.values["category"] ?? "—"),
          .init(text: WorkbenchFormat.dayLabel(row.entry.day), sortKey: row.entry.day),
          .init(text: row.reference("recordID")?.name ?? "—"),
          .init(text: L10n.text(hidden || documentAvailable(row) ? "Local link" : "File missing"),
            pill: hidden || documentAvailable(row))],
          icon: "doc")
      }, financialColumns: [0], selection: $selectedID, actions: { id in
        guard let row = rows.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
        return AnyView(rowActions(row))
      }, loading: loading)
    if let selected = rows.first(where: { $0.id == selectedID }) {
      return AnyView(WorkbenchColumns(minimumPrimaryWidth: 565, secondaryWidth: 274) {
        table
        InspectorPanel(scrolls: false, actionTitle: L10n.text("Edit"), action: { open(selected) }, actionEnabled: !hidden) {
          PanelTitle(L10n.text("Selected document"), selected.owner.name)
          FinancialContent(minHeight: 100) {
            Text(fileTitle(selected.entry) ?? selected.entry.name).font(.headline)
            if let record = selected.reference("recordID") {
              LabeledContent(L10n.text("Related record"), value: record.name)
            }
            if let path = selected.entry.values["file"], documentAvailable(selected) {
              Button(L10n.text("Open File")) { openFile(path) }.estateActionStyle()
            } else {
              Button(L10n.text("Relink file…")) { open(selected) }.estateActionStyle()
            }
          }
        }
      })
    }
    return AnyView(table)
  }

  private func documentAvailable(_ row: EstateRecord) -> Bool {
    guard !hidden, let path = row.entry.values["file"] else { return false }
    return FileManager.default.isReadableFile(atPath: path)
  }

  private func estateDocument(_ properties: [RealEstateProperty]) -> PortfolioDocument {
    var source = document
    source.realEstate = properties
    return source
  }

  private func metric(_ label: String, _ amount: Decimal?, _ icon: String, _ detail: String, loading: Bool = false) -> some View {
    MetricCard(title: L10n.text(label), value: estateMoney(amount, document.baseCurrency),
      detail: detail, symbol: icon, isLoading: loading)
  }

  private func countMetric(_ label: String, _ count: Int, _ icon: String, loading: Bool = false) -> some View {
    MetricCard(title: L10n.text(label), value: count.formatted(), detail: WorkbenchFormat.dayLabel(day),
      symbol: icon, masksValue: false, isLoading: loading)
  }
}

@MainActor func valueLine(_ title: String, _ value: Decimal?, _ currency: String, loading: Bool = false) -> some View {
  EstateReportValue(title: title, text: estateMoney(value, currency), financial: true, loading: loading)
}

@MainActor func estateValueLine(_ title: String, _ text: String, loading: Bool = false) -> some View {
  EstateReportValue(title: title, text: text, financial: false, loading: loading)
}

private struct EstateReportValue: View {
  let title: String
  let text: String
  let financial: Bool
  let loading: Bool
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    LabeledContent {
      LoadingValueLabel(isLoading: loading && (!financial || !hidden), width: 64, height: 8,
        loadingLabel: L10n.text("Calculating…")) {
        Group {
          if financial { FinancialValue(text).monospacedDigit() }
          else { Text(text) }
        }.fixedSize(horizontal: true, vertical: false)
      }
    } label: {
      Text(L10n.text(title)).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct EstatePendingValues: View {
  let labels: [String]

  init(_ labels: [String]) { self.labels = labels }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(labels, id: \.self) { label in
        LabeledContent(L10n.text(label)) { LoadingBar(width: 64, height: 8) }
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityValue(L10n.text("Calculating…"))
  }
}

@MainActor func reportPanel<Content: View>(_ title: String, subtitle: String? = nil,
  @ViewBuilder content: @escaping () -> Content
) -> some View {
  Panel {
    VStack(alignment: .leading, spacing: 10) {
      PanelTitle(title, subtitle)
      content()
    }.padding(WorkbenchStyle.panelInset).frame(maxHeight: .infinity, alignment: .topLeading)
  }
}

@MainActor func estateHistoryPoints(_ history: RealEstateHoldingsHistory, valueOnly: Bool = false) -> [EstatePoint] {
  let labels = ["Property value", "Property equity", "Outstanding debt"].map { L10n.text($0) }
  var generations = [0, 0, 0]
  var result: [EstatePoint] = []
  for point in history.points {
    let values = valueOnly ? [point.value] : [point.value, point.equity, point.debt]
    for (index, value) in values.enumerated() {
      guard value != nil else {
        generations[index] += 1
        continue
      }
      result += estatePoints(day: point.day, values: [(labels[index], value)], segment: generations[index])
    }
  }
  return result
}
