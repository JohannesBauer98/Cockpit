import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

extension EstateRecordsPage {
  var reportInterval: String {
    start == "0001-01-01" ? L10n.text("Through %@", WorkbenchFormat.dayLabel(end))
      : WorkbenchFormat.dayLabel(start) + " – " + WorkbenchFormat.dayLabel(end)
  }

  @ViewBuilder func unitsReport(_ rows: [EstateRecord], loading: Bool) -> some View {
    if showsMaintenance {
      maintenanceSummary(rows, loading: loading)
    } else {
      unitSummary(rows, loading: loading)
    }
  }

  private func unitSummary(_ rows: [EstateRecord], loading: Bool) -> some View {
    let usage = Dictionary(grouping: rows, by: { $0.owner.id }).values.compactMap { group in
      group.first.map { EstateUnitUsage(property: $0.owner, units: group.map(\.entry), at: day) }
    }
    let active = usage.reduce(0) { $0 + $1.active }
    let rented = usage.reduce(0) { $0 + $1.rented }
    let vacant = usage.reduce(0) { $0 + $1.vacant }
    let ownerUsed = usage.reduce(0) { $0 + $1.ownerUsed }
    let parts: [(title: String, count: Int, tint: Color)] = [
      (L10n.text("Rented"), rented, WorkbenchStyle.teal),
      (L10n.text("Vacancy"), vacant, WorkbenchStyle.gold),
      (L10n.text("Owner use"), ownerUsed, WorkbenchStyle.blue),
      (L10n.text("Not specified"), active - rented - vacant - ownerUsed, Color.secondary)
    ].filter { $0.1 > 0 }
    let planned = usage.reduce(0) { $0 + $1.planned }
    let next = rows.filter { $0.entry.planned || $0.entry.day > day }.min {
      ($0.entry.day, $0.owner.name, $0.id.uuidString) < ($1.entry.day, $1.owner.name, $1.id.uuidString)
    }
    return WorkbenchColumns(minimumPrimaryWidth: 270, secondaryWidth: 270, equalHeights: true, equalWidths: true) {
      unitSummaryCard("Occupancy in holdings") {
        LoadingValueLabel(isLoading: loading, width: 135, height: 18, loadingLabel: L10n.text("Calculating…")) {
          if active == 0 {
            Text(L10n.text("No units in holdings")).font(.headline)
          } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
              Text(rented.formatted()).font(.system(size: 26, weight: .semibold)).monospacedDigit()
              Text(L10n.text("of %lld rented", active)).foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine)
          }
        }
        if !loading, parts.count > 1 {
          GeometryReader { geometry in
            HStack(spacing: 0) {
              ForEach(parts, id: \.title) { part in
                Rectangle().fill(part.tint).frame(width: geometry.size.width * CGFloat(part.count) / CGFloat(active))
              }
            }.clipShape(Capsule())
          }.frame(height: 6).accessibilityHidden(true)
        }
        if !loading, parts.count > 1 || (active > 0 && rented == 0) {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { occupancyLegend(parts) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading) {
              occupancyLegend(parts)
            }
          }
        }
      }
      unitSummaryCard("Planned units") {
        LoadingValueLabel(isLoading: loading, width: 60, height: 18, loadingLabel: L10n.text("Calculating…")) {
          Text(planned.formatted()).font(.system(size: 26, weight: .semibold)).monospacedDigit()
        }
        if !loading, let next {
          Text(next.owner.name + " · " + L10n.text("Starts on %@", WorkbenchFormat.dayLabel(next.entry.day)))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private func occupancyLegend(_ parts: [(title: String, count: Int, tint: Color)]) -> some View {
    ForEach(parts, id: \.title) { part in
      HStack(spacing: 4) {
        Circle().fill(part.tint).frame(width: 6, height: 6).accessibilityHidden(true)
        Text(part.title).foregroundStyle(.secondary)
        Text(part.count.formatted()).monospacedDigit().fontWeight(.medium)
      }.font(.caption).accessibilityElement(children: .combine)
    }
  }

  private func maintenanceSummary(_ rows: [EstateRecord], loading: Bool) -> some View {
    let open = rows.filter { !$0.maintenanceCompleted }.sorted {
      ($0.maintenanceDueDay, $0.entry.name, $0.id.uuidString) < ($1.maintenanceDueDay, $1.entry.name, $1.id.uuidString)
    }
    let overdue = open.filter { $0.maintenanceOverdue(at: day) }.count
    let budgeted = open.compactMap { row in row.entry.number("amount").map { (row.owner, $0 as Decimal?) } }
    let budget = convertedTotal(budgeted, at: day)
    let missing = open.count - budgeted.count
    let budgetDetail = L10n.text("%lld open", open.count)
      + (missing > 0 ? " · " + L10n.text("%lld without a budget", missing) : "")
    return WorkbenchColumns(minimumPrimaryWidth: 270, secondaryWidth: 270, equalHeights: true, equalWidths: true) {
      unitSummaryCard(overdue > 0 ? "Overdue maintenance" : "Next maintenance") {
        LoadingValueLabel(isLoading: loading, width: 130, height: 18, loadingLabel: L10n.text("Calculating…")) {
          Text(open.first?.entry.name ?? L10n.text("No open maintenance")).font(.title3.weight(.semibold))
        }
        if !loading, let first = open.first {
          Text(first.owner.name + " · " + L10n.text(overdue > 0 ? "Due since %@" : "Due on %@",
            WorkbenchFormat.dayLabel(first.maintenanceDueDay)))
            .font(.caption).foregroundStyle(.secondary)
          if overdue > 0 {
            Text(L10n.text("%lld overdue", overdue)).font(.caption.weight(.medium))
              .foregroundStyle(WorkbenchStyle.negative)
              .padding(.horizontal, 6).padding(.vertical, 2)
              .background(WorkbenchStyle.negative.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
          }
        }
      }
      unitSummaryCard("Open maintenance budget") {
        LoadingValueLabel(isLoading: loading && !hidden, width: 130, height: 18, loadingLabel: L10n.text("Calculating…")) {
          FinancialValue(estateMoney(budget, document.baseCurrency))
            .font(.system(size: 26, weight: .semibold)).monospacedDigit()
        }
        if !loading { Text(budgetDetail).font(.caption).foregroundStyle(.secondary) }
      }
    }
  }

  private func unitSummaryCard<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 7) {
        Text(L10n.text(title)).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
        content()
      }
      .padding(WorkbenchStyle.panelInset)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  @ViewBuilder func rentalReport(_ rows: [EstateRecord], loading: Bool) -> some View {
    let reportMonth = monthOfReport
    let request = recordsRequest
    let cutoff = min(day, end)
    let filtered = !search.isEmpty || status != nil
    let scope = scoped
    EstateCalculatedReport(key: request, document: stamp, interval: "Property rent receivables", enabled: !loading,
      calculate: { [document] in
        let visibleIDs = Set(rows.map(\.id))
        try Task.checkCancellation()
        return scope.flatMap { property in
          RealEstateRentPosition.monthly(reportMonth, through: cutoff, property: property, in: document)
            .filter { !filtered || visibleIDs.contains($0.lease.id) }.map { (property, $0) }
        }
      }) { phase in
        if let error = phase.error { EstateReportError(message: error) }
        else { rentalContent(phase.value ?? [], loading: loading || phase.isLoading) }
      }
  }

  @ViewBuilder private func rentalContent(_ current: [(RealEstateProperty, RealEstateRentPosition)],
    loading: Bool
  ) -> some View {
    let schedule = rentalTotals(current, at: end)
    let label = estateMonthLabel(end) + " " + String(end.prefix(4))
    let selected = current.first { $0.1.lease.id == selectedID } ?? current.first
    HStack {
      metric("Scheduled rent", schedule.due, "calendar", label, loading: loading)
      metric("Received", schedule.paid, "wallet.bifold", label, loading: loading)
      metric("Remaining", schedule.open, "clock", label, loading: loading)
    }
    EstateTable(title: L10n.text("Monthly rent receivables"), subtitle: label,
      headers: ["Lease", "Due date", "Scheduled rent", "Received", "Remaining", "Status"].map { L10n.text($0) },
      rows: current.map { owner, rent in
        let status = if let remaining = rent.remaining {
          remaining > 0 ? (rent.received ?? 0) > 0 ? "Partially paid" : "Open"
            : (rent.credit ?? 0) > 0 ? "Rent credit" : "Paid"
        } else { "Payment unavailable" }
        return EstateTableRow(id: rent.lease.id, cells: [.init(text: rent.lease.name, label: owner.name),
          .init(text: WorkbenchFormat.dayLabel(rent.dueOn), sortKey: rent.dueOn),
          .money(rent.scheduled, currency: owner.currency), .money(rent.received, currency: owner.currency),
          .money(rent.remaining, currency: owner.currency),
          .init(text: L10n.text(status), sensitive: true)])
      }, financialColumns: [2, 3, 4, 5],
      selection: Binding(get: { selected?.1.lease.id }, set: { selectedID = $0 }),
      open: { selectedID = $0 },
      actions: { id in
        guard let (owner, rent) = current.first(where: { $0.1.lease.id == id }) else {
          return AnyView(EmptyView())
        }
        if !hidden, let remaining = rent.remaining, remaining > 0 {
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
          }.estateActionStyle())
        }
        if !rent.receipts.isEmpty {
          return AnyView(Button(L10n.text("View payments")) {
            openRentReceipts(owner, rent.receipts)
          }.estateActionStyle().disabled(hidden))
        }
        return AnyView(EmptyView())
      }, loading: loading, actionWidth: 148)
    if let (owner, rent) = selected {
      reportPanel(L10n.text("Scheduled rent breakdown"), subtitle: owner.name + " · " + rent.lease.name) {
        valueLine("Base rent", rent.baseRent, owner.currency)
        valueLine("Parking rent", rent.parking, owner.currency)
        valueLine("Utilities", rent.utilities, owner.currency)
        Divider()
        valueLine("Scheduled rent", rent.scheduled, owner.currency)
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
    let debtFree = phase.value?.contracts.isEmpty == true && !properties.isEmpty
      && properties.allSatisfy { $0.debtFree && $0.belongsToHoldings(at: day) }
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if debtFree && !hidden {
        reportPanel(L10n.text("Debt-free")) {
          Label(L10n.text("No outstanding loans recorded"), systemImage: "checkmark.circle")
            .foregroundStyle(.secondary)
          if objectID != nil {
            Button(L10n.text("Clear property filter")) { objectID = nil }.estateActionStyle()
          }
        }
      } else {
        HStack {
          metric("Loan commitments", report?.commitments, "building.columns",
            report.map { L10n.text("%lld contracts", $0.loans.count) } ?? "", loading: phase.isLoading)
          metric("Recorded outstanding debt", current?.total ?? current?.confirmedSubtotal, "chart.line.uptrend.xyaxis",
            report.map(financingBalanceDetail) ?? L10n.text("Confirmed balances"), loading: phase.isLoading)
          metric("Remaining credit", report?.remainingCredit, "arrow.down.to.line",
            L10n.text(report != nil && report?.remainingCredit == nil ? "Commitment or draw history unavailable" : "Based on recorded disbursements"),
            loading: phase.isLoading)
        }
        EstateLoanContracts(phase: phase, document: document, report: key, showProperty: objectID == nil,
          search: $search, selectedID: $selectedLoanID, clearPropertyScope: objectID == nil ? nil : { objectID = nil },
          open: open, add: add, confirmLoan: confirmLoan, confirmBalance: confirmBalance, requestRemoval: remove,
          actions: { row in
            AnyView(HStack(spacing: 8) {
              Button(L10n.text("Edit")) { open(row) }.estateActionStyle().disabled(hidden)
                .accessibilityLabel(L10n.text("Edit %@", row.entry.name))
              rowActions(row, includesEdit: false)
            })
          })
        if let owner = properties.first, properties.count == 1, owner.entries.contains(where: { $0.kind == .loan }) {
          DisclosureGroup(L10n.text("Loan forecast")) {
            projectionReport(owner, horizon: 30) { forecast in
              financingForecastChart(owner, phase: forecast)
            }.padding(.top, 8)
          }.padding(.horizontal, WorkbenchStyle.panelInset)
        }
        if let report { financingBalanceIssues(report) }
      }
    }
    .task(id: key) { [document] in
      await financingLoader.load(key, document: key.document, interval: "Financing balances") {
        try EstateFinancingValues(properties: properties, document: document, at: key.day)
      }
    }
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
      if property.acquisitionDate != nil {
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
    } else {
      reportPanel(L10n.text("Construction projects")) {
        if scoped.isEmpty {
          Text(L10n.text("No construction projects in this selection")).foregroundStyle(.secondary)
        } else {
          ForEach(scoped) { project in
            Button(project.name) { objectID = project.id }.estateActionStyle()
          }
        }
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
    let conflicts = milestones.filter { row in row.entry.planned &&
      (property.plannedConstructionEnd.map { row.entry.day > $0 } ?? false) }
    let interest = rows.filter { $0.entry.kind == .constructionInterest }
    let drawdownDetail = if loading || !draws.isEmpty {
      WorkbenchFormat.dayLabel(day)
    } else {
      L10n.text(pending.isEmpty ? "No confirmed drawdown" : "Disbursements awaiting confirmation")
    }
    let progress = EstatePurchaseProgress(property: property, document: document, at: day)
    let outstanding = progress.price.flatMap { price in progress.paid.map { max(0, price - $0) } }
    if let next = progress.next, !loading {
      reportPanel(L10n.text("Next installment"), subtitle: next.milestone.name) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 18) { nextInstallmentDetails(next, property: property) }
          VStack(alignment: .leading, spacing: 8) { nextInstallmentDetails(next, property: property) }
        }
      }
    }
    HStack {
      MetricCard(title: L10n.text("Purchase price"), value: estateMoney(progress.price, property.currency),
        detail: L10n.text("Before closing costs"), symbol: "house", isLoading: loading)
      MetricCard(title: L10n.text("Paid"), value: estateMoney(progress.paid, property.currency),
        detail: L10n.text("Confirmed purchase payments"), symbol: "checkmark", featured: true, isLoading: loading)
      MetricCard(title: L10n.text("Remaining installments"), value: estateMoney(outstanding, property.currency),
        detail: L10n.text("Purchase price less payments"), symbol: "clock", isLoading: loading)
      MetricCard(title: L10n.text("Confirmed drawdowns"),
        value: estateMoney(actual.incomplete ? nil : actual.points.last?.value, property.currency),
        detail: drawdownDetail, symbol: "building.columns", isLoading: loading)
    }
    constructionSchedule(installments, property: property, fraction: progress.paidFraction,
      featuredID: progress.next?.id, loading: loading)
    if pending.count == 1, let row = pending.first {
      Button(L10n.text("Confirm disbursement"), systemImage: "checkmark.circle") { confirmDrawdown(row) }
        .estateActionStyle().disabled(hidden)
    }
    let lastMonth = String(boundary.prefix(7))
    let schedule = (projection.value?.months ?? []).filter { String($0.end.prefix(7)) <= lastMonth }
    DisclosureGroup(isExpanded: Binding(
      get: { showConstructionDetails ?? previewsConstructionTable }, set: { showConstructionDetails = $0 }
    )) {
      VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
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
      }.padding(.top, 8)
    } label: { Text(L10n.text("Drawdowns and construction interest")) }
      .padding(.horizontal, WorkbenchStyle.panelInset)
  }

  @ViewBuilder private func nextInstallmentDetails(_ next: EstateInstallmentProgress, property: RealEstateProperty) -> some View {
    Text(WorkbenchFormat.dayLabel(next.milestone.day)).foregroundStyle(.secondary)
    FinancialValue(estateMoney(next.amounts.outstandingPayment, property.currency))
      .font(.headline).monospacedDigit()
    Button(L10n.text("Record payment"), systemImage: "plus") {
      recordInstallmentPayment(EstateRecord(owner: property, entry: next.milestone))
    }.cockpitProminentButtonStyle().fixedSize().disabled(hidden)
  }

  @ViewBuilder private func constructionSchedule(_ installments: EstateConstructionInstallments?,
    property: RealEstateProperty, fraction: Decimal?, featuredID: UUID?, loading: Bool
  ) -> some View {
    let rows = installments?.rows ?? []
    let next = rows.first { ($0.amounts.outstandingPayment ?? 0) > 0 }
    let current = rows.first { $0.id == selectedInstallmentID } ?? next ?? rows.first
    let settlement = Binding(get: { current?.id }, set: { selectedInstallmentID = $0 })
    let currency = property.currency
    if let fraction {
      reportPanel(L10n.text("Purchase price paid")) {
        FinancialContent(minHeight: 32) {
          let share = NSDecimalNumber(decimal: fraction).doubleValue
          ProgressView(value: min(1, max(0, share))) {
            Text(WorkbenchFormat.percent(share * 100, fractionDigits: 0...1))
          }.tint(WorkbenchStyle.teal)
            .accessibilityLabel(L10n.text("Purchase price paid"))
        }
      }
    }
    EstateTable(title: L10n.text("Construction milestones"),
      headers: ["Milestone", "Due date", "Installment", "Paid", "Remaining", "Status"].map { L10n.text($0) },
      rows: rows.map { row in
        EstateTableRow(id: row.id, cells: [
          .init(text: row.milestone.name), .init(text: WorkbenchFormat.dayLabel(row.milestone.day), sortKey: row.milestone.day),
          .money(row.amounts.expected, currency: currency), .money(row.amounts.paid, currency: currency),
          .money(row.amounts.outstandingPayment, currency: currency),
          .init(text: row.paymentStatus.title, sensitive: true, pill: row.paymentStatus == .paid)
        ])
      }, financialColumns: [2, 3, 4, 5], selection: settlement, open: { selectedInstallmentID = $0 }, loading: loading)
    if let current {
      reportPanel(current.milestone.name, subtitle: WorkbenchFormat.dayLabel(current.milestone.day)) {
        LabeledContent(L10n.text("Status")) { FinancialValue(current.paymentStatus.title) }
        valueLine("Remaining", current.amounts.outstandingPayment, currency)
        valueLine("Linked drawdown", current.amounts.disbursed, currency)
        HStack {
          if (current.amounts.outstandingPayment ?? 0) > 0, current.id != featuredID {
            Button(L10n.text("Record payment")) { recordInstallmentPayment(EstateRecord(owner: property, entry: current.milestone)) }
              .estateActionStyle().disabled(hidden)
          }
          Button(L10n.text("Edit")) { open(EstateRecord(owner: property, entry: current.milestone)) }
            .estateActionStyle().disabled(hidden)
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
    let usesProjection = property.acquisitionDate != nil && status != "confirmed" && search.isEmpty && kind == nil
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

  private func estateDocument(_ properties: [RealEstateProperty]) -> PortfolioDocument {
    var source = document
    source.realEstate = properties
    return source
  }

  private func metric(_ label: String, _ amount: Decimal?, _ icon: String, _ detail: String, loading: Bool = false) -> some View {
    MetricCard(title: L10n.text(label), value: estateMoney(amount, document.baseCurrency),
      detail: detail, symbol: icon, isLoading: loading)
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
