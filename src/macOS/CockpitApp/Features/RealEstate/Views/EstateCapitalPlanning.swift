import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

extension EstateNativePlanning {
  func capital(_ plan: RealEstateProjection?) -> some View {
    let history = plan?.capitalHistory(afterTax: capitalAfterTax) ?? []
    let years = plan?.years ?? []
    let loading = plan == nil
    let last = history.last { $0.contributed != nil }
    let firstTopUp = history.first { ($0.topUp ?? 0) > 0 }
    let yearEnds = years.prefix(12).map(\.end)
    let year = years.first { $0.id == selectedYear } ?? years.first
    let yearHistory = history.filter { $0.id.hasPrefix(year?.id ?? "—") }
    let yearTopUps = yearHistory.compactMap(\.topUp)
    let points = yearEnds.flatMap { end in
      let row = history.first { $0.id == end }
      return estatePoints(day: end, values: [
        (L10n.text("Equity contributed"), row?.contributed), (L10n.text("Available cash"), row?.available)
      ])
    }
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      HStack {
        EstatePlanningSegments(title: L10n.text("Cash flow basis"), selection: $capitalAfterTax, values: [false, true]) {
          L10n.text($0 ? "After estimated taxes" : "Before taxes")
        }
        drawSelector
        refinancingSelector(hasOpenRefinancing: plan.flatMap(refinancingDate) != nil)
        Spacer()
        taxExampleBadge
      }
      HStack {
        metric("Capital contribution", plan?.initialCapital, "wallet.bifold", L10n.text("Initial equity"), loading: loading)
        metric("Funding buffer", plan?.purchaseFundingBuffer, "house", L10n.text("Before construction and operating costs"), loading: loading)
        metric("First modeled top-up", firstTopUp?.topUp, "calendar",
          firstTopUp.map { WorkbenchFormat.dayLabel($0.id) } ?? L10n.text("Within the selected projection"), loading: loading)
        metric("Equity contributed", last?.contributed, "chart.line.uptrend.xyaxis",
          last.map { WorkbenchFormat.dayLabel($0.id) } ?? L10n.text(loading ? "Within the selected projection" : "Some values are unavailable"), loading: loading)
      }
      WorkbenchColumns(minimumPrimaryWidth: 455, secondaryWidth: 320) {
        VStack(alignment: .leading, spacing: 13) {
          if capitalAfterTax && plan?.issues.contains(.unreviewedTax) == true { taxPending() }
          else {
            EstateTimeChart(title: L10n.text("Capital requirement and liquidity"),
              subtitle: L10n.text("Cumulative equity and the available cash balance."),
              currency: currency, points: points, yearDates: true,
              periods: .init(ends: yearEnds, selected: year?.end,
                series: [L10n.text("Equity contributed"), L10n.text("Available cash")],
                unavailable: Set(yearEnds.filter { end in history.first { $0.id == end }?.contributed == nil }),
                select: selectYear), loading: loading)
          }
          capitalSchedule(firstTopUp: firstTopUp)
          reportPanel(L10n.text("Sale scenarios"),
            subtitle: L10n.text("Compare dates, sale proceeds, remaining debt and returns.")) {
            Button(L10n.text("Compare scenarios"), systemImage: "chart.bar.xaxis") { showScenarios = true }
              .estateActionStyle()
          }
        }

        VStack(alignment: .leading, spacing: 13) {
          reportPanel(L10n.text("Acquisition funding")) {
            valueLine("Total investment", plan?.investment, currency, loading: loading)
            valueLine("Loan commitments", plan?.commitments, currency, loading: loading)
            valueLine("Initial equity", plan?.initialCapital, currency, loading: loading)
            Divider()
            valueLine("Funding buffer", plan?.purchaseFundingBuffer, currency, loading: loading)
          }
          if let year {
            reportPanel(L10n.text("Annual details") + " · " + year.id) {
              yearPicker(years, chosen: year)
              valueLine("Scheduled equity contributions", year.scheduledCapital, currency)
              valueLine("Modeled top-ups", yearTopUps.count == yearHistory.count ? yearTopUps.reduce(0, +) : nil, currency)
              valueLine("Equity contributed", yearHistory.last?.contributed, currency)
              Button(RealEstatePlanningTab.comparison.title) { tab = .comparison }.estateActionStyle()
            }
          }
          if loading {
            reportPanel(L10n.text("Annual details")) {
              EstatePendingValues(["Scheduled equity contributions", "Modeled top-ups", "Equity contributed"])
            }
          }
          if let date = plan.flatMap(refinancingDate) { refinancingNotice(date) }
        }
      }
    }
  }

  private func capitalSchedule(firstTopUp: RealEstateCapitalPoint?) -> some View {
    let schedule = property.entries.filter { $0.kind == .capital }.sorted { $0.day < $1.day }
    return reportPanel(L10n.text("Equity in the payment schedule")) {
      ForEach(schedule) { item in
        HStack {
          Button { open(EstateRecord(owner: property, entry: item)) } label: {
            VStack(alignment: .leading, spacing: 3) {
              Text(item.name)
              Text(WorkbenchFormat.dayLabel(item.day)).font(.caption).foregroundStyle(.secondary)
            }
          }.estateActionStyle().disabled(hidden)
          Spacer()
          Text(L10n.text(item.planned ? "Planned" : "Confirmed")).font(.caption).foregroundStyle(.secondary)
          FinancialValue(estateMoney(item.number("amount").map {
            item.values["direction"] == "refund" ? -$0 : $0
          }, currency)).monospacedDigit()
        }
        Divider()
      }
      if let firstTopUp {
        valueLine("First modeled top-up", firstTopUp.topUp, currency)
        Text(WorkbenchFormat.dayLabel(firstTopUp.id)).font(.caption).foregroundStyle(.secondary)
      }
      Button(L10n.text("Plan contribution"), systemImage: "plus") { add(.capital, property, nil) }
        .estateActionStyle().disabled(hidden)
    }
  }

  func scenarios() -> some View {
    let entries = property.entries.filter { $0.kind == .scenario }.sorted { $0.day < $1.day }
    let a = entries.first { $0.id == scenarioA } ?? entries.first
    let b = entries.first { $0.id == scenarioB } ?? entries.dropFirst().first
    let request = EstateScenarioRequest(report: .init(document: stamp, day: day, propertyID: property.id),
      a: a?.id, b: b?.id, exampleTerms: exampleScenarios, exampleTax: exampleTax,
      drawMethod: drawMethod.isEmpty ? nil : drawMethod, refinancing: WorkbenchFormat.decimal(refinancing))
    return VStack(alignment: .leading, spacing: 13) {
      HStack {
        scenarioPicker("Variant A", choice: $scenarioA, item: a, entries: entries)
        scenarioPicker("Variant B", choice: $scenarioB, item: b, entries: entries)
        Spacer()
        taxExampleBadge
        Button(RealEstateKind.scenario.addTitle, systemImage: "plus") { add(.scenario, property, nil) }
          .estatePrimaryActionStyle().disabled(hidden)
      }
      EstateCalculatedReport(key: request, document: stamp, interval: "Property scenarios", enabled: !preparing, calculate: { [property, document] in
        let modeled = request.exampleTax ? property.withIllustrativeTax(at: request.report.day) : property
        let first = a.map { EstateScenarioValues.calculate($0, property: modeled, document: document, request: request, exampleRate: "3.50") }
        try Task.checkCancellation()
        let second = b.map { EstateScenarioValues.calculate($0, property: modeled, document: document, request: request, exampleRate: "4.50") }
        return [first, second]
      }) { phase in
        if preparing || previewsLoading || phase.isLoading {
          scenariosPending(a: a, b: b)
        } else if let estimates = phase.value {
          scenariosResult(estimates, hasEntries: !entries.isEmpty)
        } else if let error = phase.error {
          scenariosPending(a: a, b: b, failure: error)
        }
      }
    }
  }

  private func scenariosResult(_ estimates: [EstateScenarioValues?], hasEntries: Bool) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 455, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 13) {
        scenarioChart(estimates)
        scenarioComparison(a: estimates[0], b: estimates[1])
      }

      VStack(alignment: .leading, spacing: 13) {
        reportPanel(L10n.text("Scenario assumptions")) {
          ForEach(estimates.indices, id: \.self) { index in
            if let item = estimates[index] {
              Text(item.entry.name).fontWeight(.semibold)
              assumption("Market value growth", item.entry.number("growth"), annual: true)
              assumption("Refinancing rate", item.rate, annual: true)
              if exampleScenarios { assumption("Sale costs (%)", 3) }
              else { assumption("Sale costs (%)", item.entry.number("saleCostRate")) }
              Button(L10n.text("Edit %@", item.entry.name), systemImage: "pencil") {
                open(EstateRecord(owner: property, entry: item.entry))
              }.estateActionStyle().disabled(hidden)
              Divider()
            }
          }
          if exampleScenarios {
            Label(L10n.text("Example terms · preview only"), systemImage: "info.circle").foregroundStyle(WorkbenchStyle.gold)
          }
          Button(L10n.text(exampleScenarios ? "Back to working assumptions" : "Show example terms")) {
            exampleScenarios.toggle()
          }.estateActionStyle().disabled(!hasEntries)
        }
        if estimates.contains(where: { $0?.before.proceeds == nil }) {
          reportPanel(L10n.text("Net sale proceeds pending"),
            subtitle: L10n.text("Enter sale costs and refinancing terms through the sale month.")) {
            Button(L10n.text("Review loans")) { switchPage(.financing) }.estateActionStyle()
          }
        }
        reportPanel(L10n.text("Calculation details"),
          subtitle: L10n.text("Sale taxes are separate. The estimated tax column includes operating tax cash flows.")) {
          Text(L10n.text("Net proceeds = sale value − sale costs − debt"))
          Text(L10n.text("Gain = net proceeds + available cash − contributed equity"))
        }
      }
    }
  }

  private func scenariosPending(a: RealEstateEntry?, b: RealEstateEntry?, failure: String? = nil) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 455, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 13) {
        scenarioChart([], loading: failure == nil, failure: failure)
        if failure == nil {
          reportPanel(L10n.text("Side-by-side comparison"), subtitle: L10n.text("Settlement at month end")) {
            ReportTableLoading(titles: [L10n.text("Metric"), a?.name ?? L10n.text("Variant A"),
              b?.name ?? L10n.text("Variant B")], rowCount: 5, rowHeight: 31)
          }
        }
      }
      if failure == nil {
        reportPanel(L10n.text("Scenario assumptions")) {
          EstatePendingValues(["Market value growth", "Refinancing rate", "Sale costs (%)"])
        }
      }
    }
  }

  private func scenarioChart(_ estimates: [EstateScenarioValues?], loading: Bool = false, failure: String? = nil) -> some View {
    let dates = estimates.contains { $0 != nil } ? ["2000-01-01", "2001-01-01"] : []
    let labels = Dictionary(uniqueKeysWithValues: zip(dates, [L10n.text("Variant A"), L10n.text("Variant B")]))
    let names = ["Estimated sale value", "Outstanding debt", "Net sale proceeds"].map { L10n.text($0) }
    let points = zip(dates, estimates).flatMap { date, item in
      estatePoints(day: date, values: Array(zip(names, [item?.before.value, item?.before.debt, item?.before.proceeds])))
    }
    return EstateTimeChart(title: L10n.text("Sale and remaining debt"),
      subtitle: L10n.text("Market value at the end of each holding period."),
      currency: currency, points: points, style: .bars,
      periods: .init(ends: dates, selected: scenarioSelection, labels: labels, series: names,
        unavailable: Set(zip(dates, estimates).filter { $0.1?.before.proceeds == nil }.map(\.0)),
        select: { scenarioSelection = $0 }), loading: loading, failure: failure)
  }

  private func scenarioPicker(_ title: String, choice: Binding<UUID?>, item: RealEstateEntry?,
    entries: [RealEstateEntry]
  ) -> some View {
    Picker(L10n.text(title), selection: Binding(get: { item?.id }, set: { choice.wrappedValue = $0 })) {
      if item == nil { Text(L10n.text("None")).tag(UUID?.none) }
      ForEach(entries) { Text($0.name).tag(Optional($0.id)) }
    }.fixedSize()
  }

  private func scenarioComparison(a: EstateScenarioValues?, b: EstateScenarioValues?) -> some View {
    reportPanel(L10n.text("Side-by-side comparison"), subtitle: L10n.text("Settlement at month end")) {
      comparisonLine("Metric", a?.entry.name ?? "—", b?.entry.name ?? "—")
      comparisonLine("Sale month", a.map { WorkbenchFormat.dayLabel($0.before.saleMonth) } ?? "—",
        b.map { WorkbenchFormat.dayLabel($0.before.saleMonth) } ?? "—")
      comparisonMoney("Estimated sale value", a?.before.value, b?.before.value)
      comparisonMoney("Sale costs", a?.before.fees, b?.before.fees)
      comparisonMoney("Outstanding debt", a?.before.debt, b?.before.debt)
      comparisonMoney("Net sale proceeds", a?.before.proceeds, b?.before.proceeds)
      comparisonMoney("Equity contributed", a?.before.contribution, b?.before.contribution)
      comparisonMoney("Available cash", a?.before.remainingCash, b?.before.remainingCash)
      comparisonMoney("Gain before taxes", a?.before.gain, b?.before.gain)
      comparisonMoney("Gain including estimated operating taxes", a?.after.gain, b?.after.gain)
      comparisonLine("IRR / MIRR", returnLabel(a?.before), returnLabel(b?.before), sensitive: true)
    }
  }

  private func returnLabel(_ result: RealEstateScenarioEstimate?) -> String {
    WorkbenchFormat.percent(result?.irr, fractionDigits: 2...2) + " / " + WorkbenchFormat.percent(result?.mirr, fractionDigits: 2...2)
  }

  private func comparisonMoney(_ key: String, _ a: Decimal?, _ b: Decimal?) -> some View {
    comparisonLine(key, estateMoney(a, currency), estateMoney(b, currency), sensitive: true)
  }

  private func comparisonLine(_ key: String, _ a: String, _ b: String, sensitive: Bool = false) -> some View {
    VStack(spacing: 6) {
      HStack(alignment: .top, spacing: 8) {
        Text(L10n.text(key)).frame(maxWidth: .infinity, alignment: .leading)
        ForEach(Array([a, b].enumerated()), id: \.offset) { _, text in
          Group {
            if sensitive { FinancialValue(text).monospacedDigit() }
            else { Text(text) }
          }.frame(minWidth: 90, maxWidth: .infinity, alignment: .trailing)
        }
      }
      Divider()
    }.font(.subheadline)
  }
}

private struct EstateScenarioRequest: Hashable, Sendable {
  let report: EstateReportKey
  let a: UUID?
  let b: UUID?
  let exampleTerms: Bool
  let exampleTax: Bool
  let drawMethod: String?
  let refinancing: Decimal?
}

private struct EstateScenarioValues: Sendable {
  let entry: RealEstateEntry
  let before: RealEstateScenarioEstimate
  let after: RealEstateScenarioEstimate
  let rate: Decimal?

  static func calculate(_ entry: RealEstateEntry, property: RealEstateProperty, document: PortfolioDocument,
    request: EstateScenarioRequest, exampleRate: String
  ) -> Self {
    var scenario = entry
    if request.exampleTerms { scenario.values["saleCostRate"] = "3" }
    let rate = request.exampleTerms ? WorkbenchFormat.decimal(exampleRate) : entry.number("refinanceRate")
    let day = request.report.day
    let duration = (Int(entry.day.prefix(4)) ?? 0) - (Int(day.prefix(4)) ?? 0)
    let plan = property.projection(in: document, at: day, horizon: max(31, duration + 2),
      drawMethod: request.drawMethod, refinancingRate: rate ?? request.refinancing, marketGrowth: entry.number("growth"))
    return .init(entry: entry, before: plan.estimateSale(scenario), after: plan.estimateSale(scenario, afterTax: true), rate: rate)
  }
}
