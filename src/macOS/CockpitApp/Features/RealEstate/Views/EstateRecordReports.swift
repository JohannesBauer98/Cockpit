import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

extension EstateRecordsPage {
  func cashFlow(_ rows: [EstateRecord], showsTable: Bool) -> some View {
    let movements = rows.map { RealEstateMovement(entry: $0.entry, property: $0.owner) }
    let totals = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 0).values.first
    let total = totals ?? nil
    let operating = total.flatMap { $0.hasOperatingPayments ? $0 : nil }
    let bucketLength = yearly ? 4 : !showsTable && period == .month ? 10 : 7
    let buckets = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: bucketLength)
    let chart = EstateTimeChart(title: L10n.text("Payment flows"),
      subtitle: reportInterval, currency: document.baseCurrency,
      points: cashPoints(buckets), style: .bars, shortDates: bucketLength == 10,
      incomplete: buckets.values.contains { $0 == nil })
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if showsTable {
        HStack {
          metric("Income", operating?.income, "wallet.bifold", reportInterval)
          metric("Expenses", operating.map { $0.expenses + $0.interest + $0.principal }, "arrow.left.arrow.right", reportInterval)
          metric("Operating cash flow", operating?.net, "chart.line.uptrend.xyaxis", reportInterval)
          if movements.contains(where: { $0.entry.kind == .draw && !$0.entry.planned }) {
            metric("Loan drawdowns", total?.drawdowns, "building.columns", reportInterval)
          }
        }
        chart
        let cashRows = scoped.compactMap { property -> EstateTableRow? in
          let propertyRows = movementsFor(property, rows: rows)
          guard !propertyRows.isEmpty else { return nil }
          let amounts = RealEstateCashTotals.aggregate(propertyRows, in: document, bucketLength: 0).values.first ?? nil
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
          })
      } else {
        WorkbenchColumns(minimumPrimaryWidth: 445, secondaryWidth: 295, equalHeights: true) {
          chart
          reportPanel(L10n.text("Current view"), subtitle: reportInterval) {
            valueLine("Income", operating?.income, document.baseCurrency)
            valueLine("Expenses", operating.map { -($0.expenses + $0.interest + $0.principal) }, document.baseCurrency)
            valueLine("Operating cash flow", operating?.net, document.baseCurrency)
            if movements.contains(where: { $0.entry.kind == .draw && !$0.entry.planned }) {
              valueLine("Loan drawdowns", total?.drawdowns, document.baseCurrency)
            }
            Button(L10n.text("Open cash flow")) { switchPage(.cashFlow) }
          }
        }
      }
    }
  }

  private func movementsFor(_ property: RealEstateProperty, rows: [EstateRecord]) -> [RealEstateMovement] {
    rows.filter { $0.owner.id == property.id && $0.entry.kind.isCashFlow && !$0.entry.planned }
      .map { RealEstateMovement(entry: $0.entry, property: $0.owner) }
  }

  private func cashPoints(_ buckets: [String: RealEstateCashTotals?]) -> [EstatePoint] {
    buckets.sorted { $0.key < $1.key }.flatMap { key, bucket in
      guard let bucket else { return [EstatePoint]() }
      let iso = key.count == 4 ? key + "-01-01" : key.count == 7 ? key + "-01" : key
      return estatePoints(day: iso, values: [
        (L10n.text("Income"), bucket.hasOperatingPayments ? bucket.income : nil),
        (L10n.text("Expenses"), bucket.hasOperatingPayments ? -(bucket.expenses + bucket.interest + bucket.principal) : nil),
        (L10n.text("Operating cash flow"), bucket.hasOperatingPayments ? bucket.net : nil),
        (L10n.text("Loan drawdowns"), bucket.drawdowns)
      ])
    }
  }

  private var reportInterval: String {
    start == "0001-01-01" ? L10n.text("Through %@", WorkbenchFormat.dayLabel(end))
      : WorkbenchFormat.dayLabel(start) + " – " + WorkbenchFormat.dayLabel(end)
  }

  @ViewBuilder func unitsReport(_ rows: [EstateRecord]) -> some View {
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
    let measured = Dictionary(grouping: listed) { $0.owner.unitUse($0.entry, at: day) }
    let area = ["rented", "vacant", "owner", "unknown", "planned", "upcoming"].compactMap { key -> EstateBreakdownChart.Row? in
      let values = (measured[key] ?? []).compactMap { $0.entry.number("area") }
      guard !values.isEmpty else { return nil }
      return .init(id: key, name: statusLabel(key), first: values.reduce(0, +), second: 0)
    }
    HStack {
      if !units.isEmpty || (planned.isEmpty && upcoming.isEmpty) { countMetric("Active units", units.count, "building.2") }
      if !planned.isEmpty { countMetric("Planned units", planned.count, "building.2.crop.circle") }
      if !upcoming.isEmpty { countMetric("Upcoming units", upcoming.count, "calendar") }
      if !units.isEmpty { countMetric("Rented", rented.count, "key") }
      countMetric("Open maintenance", maintenance.count, "wrench.and.screwdriver")
    }
    WorkbenchColumns(minimumPrimaryWidth: 410, secondaryWidth: 310, equalHeights: true) {
      EstateBreakdownChart(title: L10n.text("Use by floor area"),
        subtitle: L10n.text("Units with recorded floor area"), firstLabel: L10n.text("Area (m²)"),
        unit: "area", rows: area)
      reportPanel(L10n.text("Upcoming maintenance")) {
        if maintenance.isEmpty {
          Text(L10n.text("No open maintenance")).foregroundStyle(.secondary)
        }
        ForEach(maintenance.sorted { $0.entry.day < $1.entry.day }.prefix(3)) { row in
          HStack {
            Button(row.entry.name) { open(row) }.buttonStyle(.plain).disabled(hidden)
            Spacer()
            Text(WorkbenchFormat.dayLabel(row.entry.day)).foregroundStyle(.secondary)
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

  @ViewBuilder func rentalReport(_ rows: [EstateRecord]) -> some View {
    let current = rentalRows(for: monthOfReport, rows: rows)
    let currentMonths = (0..<6).reversed().compactMap { offset -> String? in
      guard let endDate = WorkbenchFormat.day(end),
        let start = WorkbenchFormat.calendar.date(byAdding: .month, value: -offset, to: endDate)
      else { return nil }
      return String(WorkbenchFormat.iso(start).prefix(7))
    }
    let schedule = rentalTotals(current, at: end)
    let assumptions = rentalAssumptions
    let plannedRent = convertedTotal(assumptions.map { row in
      (row.owner, row.entry.number("amount").map { $0 + (row.entry.number("parking") ?? 0) })
    }, at: end)
    let points = currentMonths.flatMap { month -> [EstatePoint] in
      let totals = rentalTotals(rentalRows(for: month, rows: rows), at: min(end, month + "-01"))
      guard totals.due != nil else { return [] }
      return estatePoints(day: month + "-01", values: [(L10n.text("Scheduled rent"), totals.due),
        (L10n.text("Received"), totals.paid)])
    }
    HStack {
      metric("Scheduled rent", schedule.due, "calendar", monthOfReport)
      metric("Received", schedule.paid, "wallet.bifold", monthOfReport)
      metric("Remaining", schedule.open, "clock", monthOfReport)
      if !assumptions.isEmpty {
        metric("Planned monthly rent", plannedRent, "key", L10n.text("Base rent and parking"))
      }
    }
    let accounts = EstateTable(title: L10n.text("Monthly rent receivables"), subtitle: monthOfReport,
      headers: ["Lease", "Property", "Period", "Scheduled rent", "Received", "Remaining"].map { L10n.text($0) },
      rows: current.map { owner, rent in
        EstateTableRow(id: rent.lease.id, cells: [.init(text: rent.lease.name), .init(text: owner.name),
          .init(text: monthOfReport), .money(rent.scheduled, currency: owner.currency),
          .money(rent.received, currency: owner.currency), .money(rent.remaining, currency: owner.currency)])
      }, financialColumns: [3, 4, 5],
      actions: { id in
        if let (owner, rent) = current.first(where: { $0.1.lease.id == id }) {
          return AnyView(rowActions(EstateRecord(owner: owner, entry: rent.lease)))
        }
        return AnyView(EmptyView())
      })
    WorkbenchColumns(minimumPrimaryWidth: 430, secondaryWidth: 295, equalHeights: true) {
      EstateTimeChart(title: L10n.text("Rent due and received"),
        subtitle: L10n.text("Monthly contract amounts, before any part-month adjustments."),
        currency: document.baseCurrency, points: points, style: .bars,
        incomplete: !current.isEmpty && (schedule.due == nil || schedule.paid == nil))
      reportPanel(L10n.text("Rental overview"), subtitle: monthOfReport) {
        valueLine("Scheduled rent", schedule.due, document.baseCurrency)
        valueLine("Received", schedule.paid, document.baseCurrency)
        let open = current.filter { ($0.1.remaining ?? 0) > 0 }
        LabeledContent(L10n.text("Open receivables"), value: open.count.formatted())
        let active = current.filter { $0.1.lease.effectiveStatus(at: min(day, end)) == .active }
        LabeledContent(L10n.text("Active leases"), value: active.count.formatted())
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
          loading: phase.isLoading, failure: phase.error)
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

  private func rentalRows(for month: String, rows: [EstateRecord]) -> [(RealEstateProperty, RealEstateRentPosition)] {
    let filtersLease = !search.isEmpty || status != nil
    let visibleIDs = Set(rows.map(\.id))
    return scoped.flatMap { property in
      RealEstateRentPosition.monthly(month, through: min(day, end), property: property, in: document)
        .filter { !filtersLease || visibleIDs.contains($0.lease.id) }
        .map { (property, $0) }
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

  func financingReport(_ rows: [EstateRecord]) -> some View {
    let key = reportKey
    let phase = financingLoader.phase(for: key)
    let properties = scoped
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      switch phase {
      case .loading:
        EstateTimeChart(title: L10n.text("Outstanding debt history"),
          subtitle: L10n.text("Confirmed balances and subsequent principal movements"),
          currency: document.baseCurrency, points: [], style: .step, loading: true)
      case .failed(let error): EstateReportError(message: error)
      case .loaded(let values): financingContent(rows, values: values)
      }
      if let owner = scoped.first, scoped.count == 1, owner.usesNativePlanning {
        projectionReport(owner, horizon: 30) { forecast in
          if let plan = forecast.value { nativeLoanReport(owner, plan: plan) }
          else if let error = forecast.error { EstateReportError(message: error) }
          else { EstateReportLoading() }
        }
      }
    }
    .task(id: key) { [document] in
      await financingLoader.load(key, document: key.document, interval: "Financing balances") {
        try EstateFinancingValues(properties: properties, document: document, at: key.day)
      }
    }
  }

  @ViewBuilder private func financingContent(_ rows: [EstateRecord], values: EstateFinancingValues) -> some View {
    let report = values.debt
    let current = report.current
    let planned = rows.filter { $0.entry.kind == .loan && $0.entry.planned }
    let commitment = convertedTotal(planned.map { ($0.owner, $0.entry.number("amount")) }, at: day)
    let payments = values.payments
    let expiry = rows.compactMap { row -> (EstateRecord, String)? in
      guard row.entry.kind == .loan, let loan = row.owner.withNativePlanningInputs.entries.first(where: { $0.id == row.id }),
        let date = loan.projectedFixedRateEnd, date >= day,
        row.owner.balance(for: row.entry, at: day, in: document) != 0 else { return nil }
      return (row, date)
    }.min { $0.1 < $1.1 }
    HStack {
      metric("Loan commitments", report.commitments, "building.columns", WorkbenchFormat.dayLabel(day))
      metric("Confirmed outstanding debt", current.total ?? current.confirmedSubtotal, "chart.line.uptrend.xyaxis",
        financingBalanceDetail(report))
      metric("Remaining credit", report.remainingCredit, "arrow.down.to.line",
        L10n.text(report.remainingCredit == nil ? "Commitment or draw history unavailable" : "Based on recorded disbursements"))
    }
    HStack {
      metric("Interest paid", payments?.interest, "percent", month)
      metric("Principal paid", payments?.principal, "arrow.left.arrow.right", month)
    }
    WorkbenchColumns(minimumPrimaryWidth: 440, secondaryWidth: 295, equalHeights: true) {
      EstateTimeChart(title: L10n.text("Outstanding debt history"),
        subtitle: L10n.text("Confirmed balances and subsequent principal movements"),
        currency: document.baseCurrency, points: financingHistory(report), style: .step, shortDates: true,
        incomplete: current.total == nil && (!report.loans.isEmpty || !report.missingLoans.isEmpty))
      VStack(spacing: 12) {
        financingBalanceIssues(report)
        reportPanel(L10n.text("Next fixed-rate expiry")) {
          if let (loan, expiry) = expiry {
            Text(loan.owner.name + " · " + loan.entry.name)
            LabeledContent(L10n.text("Fixed rate until"), value: WorkbenchFormat.dayLabel(expiry))
            LabeledContent(L10n.text("Interest rate (%)")) {
              FinancialValue(WorkbenchFormat.number(loan.entry.values["rate"]))
            }
            if loan.entry.planned {
              Button(L10n.text("Edit %@", RealEstateKind.loan.title)) { open(loan) }.disabled(hidden)
            } else {
              Button(L10n.text("Loan payment")) { add(.payment, loan.owner, loan.id) }.disabled(hidden)
            }
          } else {
            Text(L10n.text("No fixed-rate expiry recorded")).foregroundStyle(.secondary)
          }
          if let first = planned.first {
            Divider()
            valueLine("Planned financing", commitment, document.baseCurrency)
            Text(first.owner.name + " · " + first.entry.name)
            Button(L10n.text("Confirm loan and balance")) { confirmBalance(first) }.disabled(hidden)
          }
        }
      }
    }
  }

  private func financingBalanceDetail(_ report: RealEstateFinancingReport) -> String {
    if report.current.total != nil { return WorkbenchFormat.dayLabel(day) }
    if report.current.confirmedSubtotal != nil { return L10n.text("Subtotal · some balances are unavailable") }
    return L10n.text("Confirmed balance pending")
  }

  @ViewBuilder private func financingBalanceIssues(_ report: RealEstateFinancingReport) -> some View {
    if !report.missingBalances.isEmpty || !report.missingLoans.isEmpty || report.hasMissingExchangeRates {
      reportPanel(L10n.text("Outstanding debt data missing")) {
        ForEach(report.missingBalances) { loan in
          VStack(alignment: .leading, spacing: 4) {
            Label(loan.entry.name, systemImage: "exclamationmark.triangle")
            if scoped.count > 1 { Text(loan.property.name).font(.caption).foregroundStyle(.secondary) }
            Button(L10n.text("Record confirmed balance")) {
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

  private func financingHistory(_ report: RealEstateFinancingReport) -> [EstatePoint] {
    let total = L10n.text("Total outstanding debt")
    var used: Set<String> = [total]
    let grouped = Dictionary(grouping: report.loans) { $0.entry.name }
    let series = report.loans.map { loan in
      let name = (grouped[loan.entry.name]?.count ?? 0) > 1
        ? loan.property.name + " · " + loan.entry.name : loan.entry.name
      var label = name
      var suffix = 1
      while !used.insert(label).inserted {
        suffix += 1
        label = "\(name) (\(suffix))"
      }
      return (loan.id, label)
    }
    var segments: [String: Int] = [:]
    return report.history.flatMap { point in
      var values = series.map { ($0.1, point.byLoan[$0.0]) }
      if series.count != 1 { values.append((total, point.total)) }
      return values.flatMap { label, value in
        if value == nil { segments[label, default: 0] += 1 }
        return estatePoints(day: point.day, values: [(label, value)], segment: segments[label, default: 0])
      }
    }
  }

  private func nativeLoanReport(_ owner: RealEstateProperty, plan: RealEstateProjection) -> some View {
    let loans = owner.entries.filter { $0.kind == .loan }
    let years = Array(plan.years.prefix(20))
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
    return WorkbenchColumns(minimumPrimaryWidth: 435, secondaryWidth: 310) {
      EstateTimeChart(title: L10n.text("Calculated debt by loan"),
        subtitle: L10n.text("Contractual draws and principal payments through year end."), currency: owner.currency,
        points: points, yearDates: true,
        periods: .init(ends: years.map(\.end), selected: nil, series: loans.map(\.name),
          unavailable: Set(years.filter { $0.debt == nil }.map(\.end)), select: { _ in }))
      reportPanel(L10n.text("Loan agreements")) {
        ForEach(loans) { loan in
          let paid = RealEstateCashTotals.financingPayments([owner], through: day, loanID: loan.id, in: document)
          Text(loan.name).font(.subheadline.weight(.semibold))
          valueLine("Loan commitments", loan.number("amount"), owner.currency)
          valueLine("Monthly payment", loan.number("monthly"), owner.currency)
          valueLine("Interest paid to date", paid?.interest, document.baseCurrency)
          Button(L10n.text("Edit %@", RealEstateKind.loan.title)) { open(EstateRecord(owner: owner, entry: loan)) }
            .estateActionStyle().disabled(hidden)
          Button(RealEstateKind.refinance.addTitle) { add(.refinance, owner, loan.id) }.estateActionStyle().disabled(hidden)
        }
      }
    }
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

  @ViewBuilder func constructionReport(_ rows: [EstateRecord]) -> some View {
    if let property = scoped.first, scoped.count == 1 {
      if property.usesNativePlanning {
        projectionReport(property, horizon: 2) { projection in
          constructionContent(rows, property: property, projection: projection)
        }
      } else {
        constructionContent(rows, property: property, projection: .failed(""))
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
    return Group { content(projectionLoader.phase(for: key)) }
      .task(id: key) { [document] in
        await projectionLoader.load(key, document: key.document, interval: "Property section forecast") {
          property.projection(in: document, at: key.day, horizon: horizon)
        }
      }
  }

  @ViewBuilder private func constructionContent(_ rows: [EstateRecord], property: RealEstateProperty,
    projection: EstateReportPhase<RealEstateProjection>
  ) -> some View {
    let milestones = rows.filter { $0.entry.kind == .milestone }
    let planRows = milestones.isEmpty
      ? rows.filter { $0.entry.kind == .draw && $0.entry.planned }
      : milestones.filter { $0.entry.planned }
    let draws = rows.filter { $0.entry.kind == .draw && !$0.entry.planned && $0.entry.day <= day }
    let pending = rows.filter { $0.entry.kind == .draw && $0.entry.planned && $0.entry.day <= day }
    let dates = Set((planRows + draws).map(\.entry.day) + [day] +
      (property.plannedConstructionEnd.map { [$0] } ?? [])).sorted()
    let plan = cumulative(planRows, on: dates, title: L10n.text("Planned"), property: property)
    let actual = cumulative(draws, on: dates.filter { $0 <= day }, title: L10n.text("Confirmed"), property: property)
    let loans = property.entries.filter { $0.kind == .loan }
    let commitments = loans.compactMap { $0.number("amount") }
    let commitment = !commitments.isEmpty && commitments.count == loans.count
      ? commitments.reduce(0, +) : nil
    let conflicts = milestones.filter { row in row.entry.planned &&
      (property.plannedConstructionEnd.map { row.entry.day > $0 } ?? false) }
    let interest = rows.filter { $0.entry.kind == .constructionInterest }
    HStack {
      MetricCard(title: L10n.text("Loan commitments"), value: estateMoney(commitment, property.currency),
        detail: L10n.text("Loan"), symbol: "building.columns")
      MetricCard(title: L10n.text("Confirmed drawdowns"),
        value: estateMoney(actual.incomplete ? nil : actual.points.last?.value, property.currency),
        detail: draws.isEmpty && !pending.isEmpty ? L10n.text("Disbursements awaiting confirmation")
          : draws.isEmpty ? L10n.text("No confirmed drawdown") : WorkbenchFormat.dayLabel(day), symbol: "clock")
      countMetric("Construction milestones", milestones.count, "flag")
    }
    if pending.count == 1, let row = pending.first {
      Button(L10n.text("Confirm disbursement"), systemImage: "checkmark.circle") { confirmDrawdown(row) }
        .estateActionStyle().disabled(hidden)
    }
    if property.usesNativePlanning {
      if let plan = projection.value { constructionLiquidity(property, confirmed: draws, plan: plan) }
      else if let error = projection.error { EstateReportError(message: error) }
      else { EstateReportLoading() }
    }
    WorkbenchColumns(minimumPrimaryWidth: 450, secondaryWidth: 295, equalHeights: true) {
      EstateTimeChart(title: L10n.text("Cumulative drawdowns"),
        subtitle: L10n.text("Planned milestones and confirmed disbursements"), currency: property.currency,
        points: plan.points + actual.points, style: .step,
        incomplete: plan.incomplete || actual.incomplete)
      reportPanel(L10n.text("Construction interest")) {
        if let completion = property.plannedConstructionEnd {
          LabeledContent(L10n.text("Planned completion"), value: WorkbenchFormat.dayLabel(completion))
        }
        constructionInterest(interest, property: property, projection: projection)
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
        Button(L10n.text("Record construction interest")) { add(.constructionInterest, property, nil) }
          .disabled(hidden)
      }
    }
  }

  private func constructionLiquidity(_ property: RealEstateProperty, confirmed: [EstateRecord],
    plan: RealEstateProjection
  ) -> some View {
    let scheduledEnd = property.entries.filter { $0.kind == .milestone }.map(\.day).max()
      ?? property.plannedConstructionEnd ?? day
    let boundary = max(scheduledEnd, confirmed.map(\.entry.day).max() ?? scheduledEnd)
    let month = String(boundary.prefix(7))
    let months = plan.months.filter { String($0.end.prefix(7)) <= month }
    let booked = Dictionary(grouping: confirmed) { String($0.entry.day.prefix(7)) }
    let purchases = L10n.text("Scheduled purchase payments")
    let planned = L10n.text("Planned drawdowns")
    let actual = L10n.text("Confirmed drawdowns")
    let points = months.flatMap { row in
      let actualDraws = booked[String(row.end.prefix(7))] ?? []
      return estatePoints(day: row.end, values: [
        (purchases, row.purchasePayments), (planned, row.plannedDrawdowns),
        (actual, actualDraws.isEmpty ? nil : drawdownTotal(actualDraws, currency: property.currency))
      ])
    }
    return EstateTimeChart(title: L10n.text("Construction funding by month"),
      subtitle: L10n.text("Purchase payments, closing costs and the draw schedule."),
      currency: property.currency, points: points, style: .bars,
      periods: .init(ends: months.map(\.end), selected: nil, monthly: true,
        series: confirmed.isEmpty ? [purchases, planned] : [purchases, planned, actual],
        unavailable: Set(months.filter { row in
          row.purchasePayments == nil || drawdownTotal(booked[String(row.end.prefix(7))] ?? [], currency: property.currency) == nil
        }.map(\.end)),
        select: { _ in }))
  }

  private func constructionInterest(_ rows: [EstateRecord], property: RealEstateProperty,
    projection: EstateReportPhase<RealEstateProjection>
  ) -> some View {
    let year = String(day.prefix(4))
    let currency = property.currency
    let planned = rows.filter { $0.entry.planned && $0.entry.day.hasPrefix(year) }
    let actual = rows.filter { !$0.entry.planned && $0.entry.day.hasPrefix(year) && $0.entry.day <= day }
    let calculated = projection.value?.years.first { $0.id == year }
    func sum(_ entries: [EstateRecord], commitment: Bool) -> Decimal? {
      let filtered = entries.filter { ($0.entry.values["category"] == "commitment") == commitment }
      guard !filtered.isEmpty, filtered.allSatisfy({ $0.entry.hasCurrentLink(in: document, currency: currency) })
      else { return nil }
      return filtered.compactMap { $0.entry.number("amount") }.reduce(0, +)
    }
    return VStack(spacing: 8) {
      Text(year).font(.caption).foregroundStyle(.secondary)
      if property.usesNativePlanning && status != "confirmed" && search.isEmpty && kind == nil {
        if projection.isLoading {
          ProgressView(L10n.text("Calculating…")).controlSize(.small)
        } else {
          valueLine("Planned construction-period interest", calculated?.constructionInterest, currency)
          valueLine("Planned commitment interest", calculated?.commitmentInterest, currency)
        }
        Text(L10n.text("Calculated from disbursements and contract terms")).font(.caption).foregroundStyle(.secondary)
      } else {
        valueLine("Planned construction-period interest", sum(planned, commitment: false), currency)
        valueLine("Planned commitment interest", sum(planned, commitment: true), currency)
      }
      valueLine("Construction-period interest paid", sum(actual, commitment: false), currency)
      valueLine("Commitment interest paid", sum(actual, commitment: true), currency)
    }
  }

  private func cumulative(_ rows: [EstateRecord], on dates: [String], title: String,
    property: RealEstateProperty
  ) -> (points: [EstatePoint], incomplete: Bool) {
    let grouped = Dictionary(grouping: rows) { $0.entry.day }
    var cumulative: Decimal = 0
    var result: [EstatePoint] = []
    for date in dates {
      let bucket = grouped[date] ?? []
      if bucket.isEmpty && result.isEmpty { continue }
      guard let amount = drawdownTotal(bucket, currency: property.currency) else { return (result, true) }
      cumulative += amount
      result += estatePoints(day: date, values: [(title, cumulative)])
    }
    return (result, false)
  }

  private func drawdownTotal(_ rows: [EstateRecord], currency: String) -> Decimal? {
    var result: Decimal = 0
    for row in rows {
      guard let amount = row.entry.number("amount"), row.entry.hasCurrentLink(in: document, currency: currency)
      else { return nil }
      result += amount
    }
    return result
  }

  func valuationsReport(_ rows: [EstateRecord]) -> some View {
    let request = recordsRequest
    let phase = valuationLoader.phase(for: request)
    let properties = scoped
    return EstateTimeChart(title: L10n.text("Market value history"), subtitle: reportInterval,
      currency: document.baseCurrency, points: phase.value.map { estateHistoryPoints($0, valueOnly: true) } ?? [],
      style: .step, loading: phase.isLoading, failure: phase.error)
      .task(id: request) { [document] in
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

  @ViewBuilder func planningReport(_ rows: [EstateRecord]) -> some View {
    let forecasts = rows.filter { $0.entry.kind == .annualPlan && $0.entry.planned }
    Picker(L10n.text("Planning view"), selection: Binding(get: { comparePlan },
      set: { planningTab = $0 ? .comparison : .forecast })) {
      Text(L10n.text("Forecast")).tag(false)
      Text(L10n.text("Plan and actual")).tag(true)
    }.labelsHidden().pickerStyle(.segmented).fixedSize()
    if comparePlan {
      planComparison(forecasts)
    } else if let property = scoped.first, scoped.count == 1 {
      let chart = estateForecast(forecasts.map(\.entry), property: property)
      let rent = property.entries.filter { $0.kind == .rentPlan }.min { $0.day < $1.day }
      WorkbenchColumns(minimumPrimaryWidth: 445, secondaryWidth: 295, equalHeights: true) {
        EstateTimeChart(title: L10n.text("Forecast value and debt"), subtitle: L10n.text("Editable annual forecasts"),
          currency: property.currency, points: chart.points, incomplete: chart.incomplete)
        reportPanel(L10n.text("Rent assumptions")) {
          if let rent {
            valueLine("Base rent", rent.number("amount"), property.currency)
            valueLine("Parking rent", rent.number("parking"), property.currency)
            LabeledContent(L10n.text("Vacancy (%)")) { FinancialValue(WorkbenchFormat.number(rent.values["vacancy"])) }
            Button(L10n.text("Edit assumptions")) { open(EstateRecord(owner: property, entry: rent)) }.disabled(hidden)
          } else {
            Button(L10n.text("Rent forecast")) { add(.rentPlan, property, nil) }.disabled(hidden)
          }
        }
      }
      if let next = forecasts.reversed().first(where: { row in
        EstateWorkbookDebtChoice.archived(for: row.entry, in: row.owner)?.source(for: row.entry) == .unresolved
      }) {
        Button(L10n.text("Review open balance for %@", String(next.entry.day.prefix(4))), systemImage: "building.columns") {
          chooseDebtSource(next)
        }.disabled(hidden)
      }
    } else if !forecasts.isEmpty {
      reportPanel(L10n.text("Forecast value and debt")) {
        Text(L10n.text("Choose a property to view its forecast."))
      }
    }
  }

  private func planComparison(_ forecasts: [EstateRecord]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      EstateTable(title: L10n.text("Annual cash flow"), subtitle: L10n.text("Amounts for your ownership share"),
        headers: ["Year", "Property", "Forecast before tax", "Recorded before tax", "Actual minus plan", "Status"].map {
          L10n.text($0)
        }, rows: forecasts.map(comparisonRow), financialColumns: [2, 3, 4],
        open: { id in if let row = forecasts.first(where: { $0.id == id }), !hidden { open(row) } })
      Text(L10n.text("Differences require a full year and matching tax and principal bases. Drawdowns are excluded."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private func comparisonRow(_ row: EstateRecord) -> EstateTableRow {
    let year = String(row.entry.day.prefix(4))
    let end = year + "-12-31"
    let start = year + "-01-01"
    let principal = row.entry.values["principalBasis"].flatMap(RealEstatePrincipalBasis.init(rawValue:))
    let forecastKey = cashFlowBasis(row) == .beforeTaxes ? "amount" : "beforeTaxForecast"
    let expected = principal.flatMap { _ in row.entry.number(forecastKey) }.map { $0 * row.owner.fraction }
    let expectedLabel = [row.entry.cashFlowSource(for: forecastKey), principal.map(principalLabel)]
      .compactMap { $0 }.joined(separator: " · ")
    let actual = row.owner.recordedPlanCashFlow(from: start, through: min(day, end),
      principal: principal ?? .included, in: document)
    let difference = day >= end ? actual.flatMap { actual in expected.map { actual - $0 } } : nil
    let status: String
    if day < end { status = L10n.text("Year still open") }
    else if expected == nil { status = L10n.text("No comparable forecast") }
    else if actual == nil { status = L10n.text("No complete payment data") }
    else { status = L10n.text("Recorded") }
    let currency = row.owner.currency
    return EstateTableRow(id: row.id, cells: [
      .init(text: year), .init(text: row.owner.name),
      .money(expected, currency: currency, label: expectedLabel.isEmpty ? nil : expectedLabel),
      .money(actual, currency: currency, label: principalLabel(principal ?? .included)),
      .money(difference, currency: currency), .init(text: status)
    ])
  }

  private func principalLabel(_ basis: RealEstatePrincipalBasis) -> String {
    L10n.text(basis == .included ? "Includes principal" : "Excludes principal")
  }

  private func cashFlowBasis(_ row: EstateRecord) -> RealEstateCashFlowBasis? {
    if let explicit = row.entry.values["cashFlowBasis"].flatMap(RealEstateCashFlowBasis.init(rawValue:)) {
      return explicit
    }
    // The older importer stored line 31 with its sheet label and no basis.
    if row.entry.values["source"] == "Jahres-Cashflow", row.entry.values["workbookKey"] == nil,
      row.owner.sourceSheets?.first(where: { $0.id == "Jahres-Cashflow" })?.rows
        .first(where: { $0.id == 31 })?.cells["B31"]?.contains("nach Steuern & Tilgung") == true {
      return .afterTaxes
    }
    return nil
  }

  func cashFlowLabel(_ row: EstateRecord) -> String? {
    let tax = cashFlowBasis(row).map { L10n.text($0 == .afterTaxes ? "After estimated taxes" : "Before personal taxes") }
      ?? L10n.text("Basis unspecified")
    let principal = row.entry.values["principalBasis"].flatMap(RealEstatePrincipalBasis.init(rawValue:))
    return [row.entry.cashFlowSource(for: "amount"), tax, principal.map(principalLabel)]
      .compactMap { $0 }.joined(separator: " · ")
  }

  func documentSection(_ rows: [EstateRecord]) -> some View {
    let table = EstateTable(title: L10n.text("Documents"),
      headers: ["File", "Property", "Category", "Date", "Related record", "Status"].map { L10n.text($0) },
      rows: rows.map { row in
        EstateTableRow(id: row.id, cells: [.init(text: fileTitle(row.entry) ?? row.entry.name, sensitive: true),
          .init(text: row.owner.name), .init(text: row.entry.values["category"] ?? "—"),
          .init(text: WorkbenchFormat.dayLabel(row.entry.day), sortKey: row.entry.day),
          .init(text: row.reference("recordID")?.name ?? "—"), .init(text: L10n.text("Local link"), pill: true)],
          icon: "doc")
      }, financialColumns: [0], selection: $selectedID, actions: { id in
        guard let row = rows.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
        return AnyView(rowActions(row))
      })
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
            if let path = selected.entry.values["file"] { Button(L10n.text("Open File")) { openFile(path) } }
          }
        }
      })
    }
    return AnyView(table)
  }

  private func estateDocument(_ properties: [RealEstateProperty]) -> PortfolioDocument {
    var source = document
    source.realEstate = properties
    return source
  }

  private func metric(_ label: String, _ amount: Decimal?, _ icon: String, _ detail: String) -> some View {
    MetricCard(title: L10n.text(label), value: estateMoney(amount, document.baseCurrency),
      detail: detail, symbol: icon)
  }

  private func countMetric(_ label: String, _ count: Int, _ icon: String) -> some View {
    MetricCard(title: L10n.text(label), value: count.formatted(), detail: WorkbenchFormat.dayLabel(day),
      symbol: icon, masksValue: false)
  }
}

@MainActor func valueLine(_ title: String, _ value: Decimal?, _ currency: String) -> some View {
  LabeledContent {
    FinancialValue(estateMoney(value, currency)).monospacedDigit().fixedSize(horizontal: true, vertical: false)
  } label: {
    Text(L10n.text(title)).fixedSize(horizontal: false, vertical: true)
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
