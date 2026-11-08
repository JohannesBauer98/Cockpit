import AppContracts
import AppInterface
import Charts
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package enum AnalysisTab: String, CaseIterable, Identifiable {
  case returns = "Rendite"
  case income = "Erträge"
  case risk = "Risiko"
  case securities = "Wertpapiere"
  case benchmark = "Benchmark"
  package var id: Self { self }
}

package struct PerformancePage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let onSecurity: (String) -> Void
  package let edit: (PortfolioCore.Transaction) -> Void
  @State private var tab: AnalysisTab = .returns
  @State private var attribution: PerformanceAttribution?
  @State private var items: [SecurityPerformance] = []
  @State private var benchmark: BenchmarkResult?
  @State private var income: [PortfolioCore.Transaction] = []
  @State private var benchmarkId = ""
  @State private var profileId = ""
  @State private var search = ""
  @State private var completed: AnalysisKey?
  @State private var failure: String?

  private var benchmarks: [Security] { visibility.securities(in: model.document) }
  private var selectedBenchmark: String {
    benchmarks.contains { $0.id == benchmarkId } ? benchmarkId : ""
  }
  private var key: AnalysisKey {
    AnalysisKey(model, selection: tab.rawValue + selectedBenchmark)
  }
  private var pending: Bool { completed != key }

  package var body: some View {
    PageTitle(
      title: "Performance",
      subtitle: L10n.text("Performance, returns and income in the selected period.")
    ) { ReportScopePicker(model: model) }
    HStack {
      Picker(L10n.text("Analysis"), selection: $tab) {
        ForEach(AnalysisTab.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 385)
      Spacer()
      PeriodPicker(model: model)
    }
    DataWarnings(
      title: L10n.text("Valuation Notes"), messages: valuationWarnings(model.overview))
    if !pending, let failure {
      DataWarnings(
        title: L10n.text("Could Not Calculate Metrics"), messages: [failure])
    }
    Group {
      switch tab {
      case .returns: returnsPanel
      case .income: incomePanel
      case .risk: riskPanel
      case .securities: securityPanel
      case .benchmark: benchmarkPanel
      }
    }.task(id: key) { await load() }
      .onChange(of: model.documentIdentity) { _, _ in profileId = "" }
  }

  private var returnsPanel: some View {
    let overview = model.overview
    return Group {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 145), spacing: 10), count: 3),
        spacing: 10
      ) {
        MetricCard(
          title: L10n.text("Internal Rate of Return"),
          value: WorkbenchFormat.percent(overview?.irr, signed: true),
          detail: L10n.text("Money-Weighted Return"), symbol: "chart.xyaxis.line", featured: true,
          masksValue: false)
        MetricCard(
          title: L10n.text("Time-Weighted Rate of Return"),
          value: WorkbenchFormat.percent(overview?.twr, signed: true),
          detail: L10n.text("Adjusted for external cash flows"), symbol: "waveform.path",
          masksValue: false)
        MetricCard(
          title: L10n.text("Cost Basis", key: "security.costBasisValue"),
          value: WorkbenchFormat.money(
            overview?.invested, overview?.baseCurrency ?? model.document.baseCurrency),
          detail: L10n.text("Open positions as of the valuation date"), symbol: "wallet.bifold")
      }
      PerformanceProfilePanel(model: model, selection: $profileId)
      if !pending, let attribution { attributionPanel(attribution) }
    }
  }

  private func attributionPanel(_ value: PerformanceAttribution) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          L10n.text("Performance Contributions"),
          L10n.text("Income, costs and market movements during the period"))
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], alignment: .leading,
          spacing: 11
        ) {
          metricDetail(
            L10n.text("Opening Value"), WorkbenchFormat.money(value.startValue, value.currency))
          metricDetail(
            L10n.text("Closing Value"), WorkbenchFormat.money(value.endValue, value.currency))
          metricDetail(
            L10n.text("Net External Inflows"),
            WorkbenchFormat.money(value.netExternalFlows, value.currency))
          metricDetail(
            L10n.text("Gross Income"), WorkbenchFormat.money(value.earningsGross, value.currency))
          metricDetail(L10n.text("Fees"), WorkbenchFormat.money(value.fees, value.currency))
          metricDetail(L10n.text("Taxes"), WorkbenchFormat.money(value.taxes, value.currency))
          metricDetail(
            L10n.text("Realised Capital Gains"),
            WorkbenchFormat.money(value.realizedGain, value.currency))
          metricDetail(
            L10n.text("Unrealised Capital Gains"),
            WorkbenchFormat.money(value.unrealizedGain, value.currency)
          )
          metricDetail(
            L10n.text("Currency Effect"), WorkbenchFormat.money(value.currencyGain, value.currency))
          metricDetail(
            L10n.text("Asset and Currency Effect"),
            WorkbenchFormat.money(value.investmentAndCurrencyChange, value.currency))
        }
        DataWarnings(title: L10n.text("Notes"), messages: value.warnings)
      }.padding(14)
    }
  }

  private var incomePanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Income Transactions"),
          L10n.text("Dividends and interest in the reporting scope")
        ).padding(
          [.horizontal, .top], 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else if income.isEmpty {
          EmptyPanel(
            L10n.text("No Income in This Period"),
            L10n.text("Change the period or reporting scope."))
        } else {
          if case .group = model.reportScopeSelection {
            Text(
              L10n.text(
                "Amounts reflect group weights. Editing opens the original transaction.")
            )
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
          }
          BookingTable(rows: income, document: model.document) { row in
            if let original = originalReportBooking(row, in: model.document) {
              edit(original)
            }
          }
        }
      }
    }
  }

  @ViewBuilder private var riskPanel: some View {
    let result = calculateRisk(model.overview?.timeline ?? [])
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(
          L10n.text("Risk Metrics"), L10n.text("Volatility and drawdowns in the selected period")
        )
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], alignment: .leading,
          spacing: 12
        ) {
          metricDetail(
            L10n.text("Volatility (Annualised)"),
            WorkbenchFormat.percent(result.annualizedVolatilityPercent))
          metricDetail(
            L10n.text("Volatility in Period"),
            WorkbenchFormat.percent(result.periodVolatilityPercent))
          metricDetail(
            L10n.text("Downside Deviation"),
            WorkbenchFormat.percent(result.downsideDeviationPercent)
          )
          metricDetail(
            L10n.text("Maximum Drawdown"), WorkbenchFormat.percent(result.maxDrawdownPercent))
          metricDetail(
            L10n.text("Drawdown Start / End"),
            "\(WorkbenchFormat.dayLabel(result.maxDrawdownStart)) – \(WorkbenchFormat.dayLabel(result.maxDrawdownEnd))"
          )
          metricDetail(
            L10n.text("Longest Drawdown"),
            result.longestDrawdownDays.map { L10n.text("%@ days", String(describing: $0)) } ?? "—")
          metricDetail(
            L10n.text("Longest Recovery Time"),
            result.longestRecoveryDays.map { L10n.text("%@ days", String(describing: $0)) } ?? "—")
          metricDetail(L10n.text("Trading Days Observed"), String(result.observations))
        }
        DataWarnings(title: L10n.text("Risk Assessment Notes"), messages: result.warnings)
      }.padding(14)
    }
    RiskReturnPanel(model: model, portfolioRisk: result, onSecurity: onSecurity)
  }

  private var securityPanel: some View {
    let securities = visibility.visibleSecurityIDs(in: model.document)
    let visible = items.filter { securities.contains($0.securityId) }
    let rows = visible.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
      .sorted { left, right in
        if hidesFinancialValues {
          return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
        return (WorkbenchFormat.decimal(left.endValue) ?? 0)
          > (WorkbenchFormat.decimal(right.endValue) ?? 0)
      }.map(SecurityResult.init)
    return Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          title: L10n.text("Security Performance"),
          subtitle: L10n.text("Return and income by security")
        ) {
          SearchField(placeholder: L10n.text("Search for a security"), value: $search)
        }.padding([.horizontal, .top], 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else if rows.isEmpty {
          EmptyPanel(
            L10n.text("No Security Performance"),
            visible.isEmpty && !items.isEmpty
              ? L10n.text(
                "Show inactive securities under Settings → General.")
              : L10n.text("No metrics are available for this selection."))
        } else {
          SortableTable(rows) { sort in
            TableColumn(L10n.text("Security"), sortUsing: sort.text("security", { $0.value.name }))
            { row in
              Button(row.value.name) { onSecurity(row.id) }.buttonStyle(.link).lineLimit(1)
            }.width(min: 140)
            TableColumn(
              L10n.text("Closing Value"), sortUsing: sort.decimal("closing", { $0.value.endValue })
            ) { row in
              FinancialValue(
                WorkbenchFormat.money(row.value.endValue, row.value.currency)
              ).monospacedDigit()
            }.width(min: 74, ideal: 100)
            TableColumn(
              L10n.text("Time-Wtd. Return"), sortUsing: sort.number("twr", { $0.value.twr })
            ) { row in
              Text(WorkbenchFormat.percent(row.value.twr, signed: true)).monospacedDigit()
            }.width(min: 80, ideal: 96)
            TableColumn(L10n.text("IRR"), sortUsing: sort.number("irr", { $0.value.irr })) { row in
              Text(WorkbenchFormat.percent(row.value.irr, signed: true)).monospacedDigit()
            }.width(min: 67, ideal: 85)
            TableColumn(
              L10n.text("Dividends"), sortUsing: sort.decimal("dividends", { $0.value.dividends })
            ) { row in
              FinancialValue(
                WorkbenchFormat.money(row.value.dividends, row.value.currency)
              ).monospacedDigit()
            }.width(min: 71, ideal: 92)
            TableColumn(L10n.text("Fees"), sortUsing: sort.decimal("fees", { $0.value.fees })) {
              row in
              FinancialValue(
                WorkbenchFormat.money(row.value.fees, row.value.currency)
              ).monospacedDigit()
            }.width(min: 62, ideal: 76)
            TableColumn(L10n.text("Taxes"), sortUsing: sort.decimal("taxes", { $0.value.taxes })) {
              row in
              FinancialValue(
                WorkbenchFormat.money(row.value.taxes, row.value.currency)
              ).monospacedDigit()
            }.width(min: 56, ideal: 70)
          }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
            height: tableHeight(rows.count))
        }
        DataWarnings(
          title: L10n.text("Security Performance Notes"),
          messages: visible.flatMap { row in row.warnings.map { "\(row.name): \($0)" } }
        )
        .padding(.horizontal, 14).padding(.bottom, 8)
      }
    }
  }

  private var benchmarkPanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(
          title: "Benchmark", subtitle: L10n.text("Compare with a security’s quote history")
        ) {
          Picker(
            L10n.text("Security"),
            selection: Binding(get: { selectedBenchmark }, set: { benchmarkId = $0 })
          ) {
            Text(L10n.text("Select Benchmark")).tag("")
            ForEach(benchmarks) {
              Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
            }
          }.labelsHidden().frame(maxWidth: 215)
        }
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 130)
        } else if let benchmark {
          HStack(spacing: 20) {
            metricDetail(
              L10n.text("Benchmark Return in Period"),
              WorkbenchFormat.percent(benchmark.changePercent, signed: true))
            metricDetail(
              L10n.text("Annualized Benchmark Return"),
              WorkbenchFormat.percent(benchmark.annualizedReturnPercent, signed: true))
            metricDetail(
              L10n.text("Portfolio, Time-Weighted"),
              WorkbenchFormat.percent(model.overview?.twr, signed: true)
            )
          }
          FinancialContent(minHeight: 215) {
            BenchmarkChart(
              benchmark: benchmark, portfolio: model.overview?.timeline ?? []
            )
            .id(selectedBenchmark)
          }
          DataWarnings(title: L10n.text("Benchmark Notes"), messages: benchmark.warnings)
        } else {
          EmptyPanel(
            L10n.text("No Benchmark Selected"),
            L10n.text("Select a security with quote history."),
            symbol: "chart.line.uptrend.xyaxis")
        }
      }.padding(14)
    }
  }

  @MainActor private func load() async {
    let key = key
    let request = ReportAnalysisRequest(model)
    let selection = tab
    let securityId = selectedBenchmark
    failure = nil
    do {
      switch selection {
      case .returns:
        attribution = try await calculateReport {
          let context = try request.prepare()
          return try calculateAttribution(
            context.document, options: reportOptionsWithStart(context))
        }
      case .securities:
        items = try await calculateReport {
          let context = try request.prepare()
          return try calculateSecurityPerformance(
            context.document, options: reportOptionsWithStart(context))
        }
      case .benchmark:
        benchmark = nil
        if !securityId.isEmpty {
          benchmark = try await calculateReport {
            let context = try request.prepare()
            return try calculateBenchmark(
              context.document, securityId: securityId, options: reportOptionsWithStart(context))
          }
        }
      case .income:
        income = try await calculateReport { reportIncomeBookings(try request.prepare()) }
      case .risk: break
      }
    } catch {
      if !Task.isCancelled {
        failure = error.localizedDescription
        attribution = nil
        items = []
        income = []
      }
    }
    if !Task.isCancelled { completed = key }
  }

  package init(
    model: FeatureModel, onSecurity: @escaping (String) -> Void,
    edit: @escaping (PortfolioCore.Transaction) -> Void
  ) {
    self.model = model
    self.onSecurity = onSecurity
    self.edit = edit
  }
}

package struct PerformanceProfilePanel: View {
  @ObservedObject package var model: FeatureModel
  @Binding package var selection: String
  @State private var rendered: DashboardReportResult?
  @State private var completed: AnalysisKey?
  @State private var showingProfiles = false

  private var profiles: [ChartProfile] {
    DashboardChartCatalog(model.document.chartProfiles).profiles(isReturn: true)
  }

  private var profileId: String? {
    profiles.first { $0.id == selection }?.id ?? profiles.first?.id
  }

  private var key: AnalysisKey { AnalysisKey(model, selection: profileId ?? "") }

  package var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: L10n.text("Return over Time"),
          subtitle: L10n.text("Time-weighted return and selected comparisons")
        ) {
          HStack(spacing: 8) {
            if !profiles.isEmpty {
              ChartProfilePicker(profiles: profiles, selection: $selection)
                .labelsHidden().frame(maxWidth: 250)
            }
            MoreActionsMenu(L10n.text("More actions for %@", L10n.text("Return over Time"))) {
              Button { showingProfiles = true } label: {
                Label(L10n.text("Chart Profiles"), systemImage: "slider.horizontal.3")
              }
            }
          }
        }
        if profiles.isEmpty {
          WealthChart(
            points: model.overview?.timeline ?? [],
            currency: model.overview?.baseCurrency ?? model.document.baseCurrency,
            returnSeries: true)
        } else {
          if completed != key {
            ProgressView(L10n.text("Calculating Chart"))
              .frame(maxWidth: .infinity, minHeight: 110)
          } else if let rendered {
            switch rendered.report {
            case .chart(let output, let isReturn):
              DashboardSeriesChart(
                output: output, isReturn: isReturn, currency: model.document.baseCurrency,
                height: 230)
            case .unavailable(let message):
              DataWarnings(
                title: L10n.text("Could Not Calculate Profile"), messages: [message])
            default: EmptyView()
            }
            DataWarnings(title: L10n.text("Valuation Notes"), messages: rendered.warnings)
          }
        }
      }.padding(14)
    }
    .task(id: key) { await load() }
    .sheet(isPresented: $showingProfiles) {
      ChartProfilesSheet(model: model, initialSet: .performance, initialProfileId: profileId) { profile in
        if profile?.set == .performance { selection = profile?.id ?? "" }
      }
    }
    .onChange(of: model.documentIdentity) { _, _ in
      completed = nil
      rendered = nil
    }
    .onChange(of: profiles.map(\.id)) { _, ids in
      if !ids.contains(selection) { selection = "" }
    }
  }

  private func load() async {
    guard let profileId else { return }
    let key = key
    let request = ReportAnalysisRequest(model)
    let result: DashboardReportResult
    do {
      result = try await calculateReport {
        try renderPerformanceChartProfile(profileId, request: request)
      }
    } catch {
      result = DashboardReportResult(report: .unavailable(error.localizedDescription))
    }
    guard !Task.isCancelled, key == self.key else { return }
    rendered = result
    completed = key
  }

  package init(model: FeatureModel, selection: Binding<String>) {
    self.model = model
    self._selection = selection
  }
}

package struct SecurityResult: Identifiable {
  package var id: String { value.securityId }
  package let value: SecurityPerformance

  package init(value: SecurityPerformance) {
    self.value = value
  }
}

package struct BenchmarkChart: View {
  private struct Point: Identifiable {
    let date: Date
    var portfolio: Double?
    var benchmark: Double?
    var id: Date { date }
  }

  private let points: [Point]
  private let dates: [Date]
  private let portfolioCount: Int
  private let benchmarkCount: Int
  private let baseline: Double
  @State private var selection = ChartSelection<Date>()

  package init(benchmark: BenchmarkResult, portfolio: [TimelinePoint]) {
    var byDate: [Date: Point] = [:]
    for point in portfolio {
      guard let date = WorkbenchFormat.day(point.date), let value = point.returnPercent,
        value.isFinite
      else { continue }
      byDate[date, default: Point(date: date)].portfolio = value
    }
    for point in benchmark.timeline {
      guard let date = WorkbenchFormat.day(point.date), point.returnPercent.isFinite else {
        continue
      }
      byDate[date, default: Point(date: date)].benchmark = point.returnPercent
    }
    let dates = byDate.keys.sorted()
    let points = dates.compactMap { byDate[$0] }
    let portfolioValues = points.compactMap(\.portfolio)
    self.dates = dates
    self.points = points
    portfolioCount = portfolioValues.count
    benchmarkCount = points.count { $0.benchmark != nil }
    baseline = portfolioValues.min() ?? 0
  }

  package var body: some View {
    if let first = dates.first, let last = dates.last {
      let selected = selection.value.flatMap { date in points.first { $0.date == date } }
      let calendar = WorkbenchFormat.calendar
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(points) { point in
            if let value = point.portfolio {
              if portfolioCount > 1 {
                AreaMark(
                  x: .value(L10n.text("Date"), point.date),
                  yStart: .value(L10n.text("Lower bound"), baseline),
                  yEnd: .value(L10n.text("Return"), value)
                )
                .foregroundStyle(WorkbenchChartStyle.areaGradient())
                .accessibilityHidden(true)
                LineMark(
                  x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Return"), value),
                  series: .value(L10n.text("Series"), "Portfolio")
                )
                .foregroundStyle(WorkbenchChartStyle.primary)
                .lineStyle(WorkbenchChartStyle.lineStroke)
              } else {
                returnPoint(date: point.date, value: value, color: WorkbenchChartStyle.primary)
              }
            }
            if let value = point.benchmark {
              if benchmarkCount > 1 {
                LineMark(
                  x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Return"), value),
                  series: .value(L10n.text("Series"), "Benchmark")
                )
                .foregroundStyle(WorkbenchChartStyle.muted)
                .lineStyle(WorkbenchChartStyle.comparisonStroke)
              } else {
                returnPoint(date: point.date, value: value, color: WorkbenchChartStyle.muted)
              }
            }
          }
          if let selected {
            ChartSelectionRule(date: selected.date)
            if let value = selected.portfolio, portfolioCount > 1 {
              returnPoint(date: selected.date, value: value, color: WorkbenchChartStyle.primary)
                .accessibilityHidden(true)
            }
            if let value = selected.benchmark, benchmarkCount > 1 {
              returnPoint(date: selected.date, value: value, color: WorkbenchChartStyle.muted)
                .accessibilityHidden(true)
            }
          }
        }
        .chartPointerSelection($selection) { proxy, point, _ in
          nearestChartValue(to: proxy.value(atX: point.x, as: Date.self), in: dates)
        }
        .workbenchDateAxis(spansYears: !calendar.isDate(first, equalTo: last, toGranularity: .year))
        .workbenchValueAxis { WorkbenchFormat.percent($0, fractionDigits: 0...2) }
        .frame(height: 215)
        .accessibilityLabel(L10n.text("Benchmark and Portfolio Comparison"))

        HStack(spacing: 14) {
          Label("Portfolio", systemImage: "minus").foregroundStyle(WorkbenchChartStyle.primary)
          Label("Benchmark", systemImage: "ellipsis").foregroundStyle(WorkbenchChartStyle.muted)
        }.font(.caption)

        ChartDetailStrip(
          title: selected.map { WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0.date)) },
          values: [
            .init(
              label: "Portfolio", value: WorkbenchFormat.percent(selected?.portfolio, signed: true),
              color: WorkbenchChartStyle.primary),
            .init(
              label: "Benchmark", value: WorkbenchFormat.percent(selected?.benchmark, signed: true),
              color: WorkbenchChartStyle.muted),
          ])
      }
      .onChange(of: first) { _, _ in selection.reset() }
      .onChange(of: last) { _, _ in selection.reset() }
    } else {
      EmptyPanel(
        L10n.text("No Valuation Series Available"),
        L10n.text("Complete returns are unavailable for the period."),
        symbol: "chart.xyaxis.line")
    }
  }

  private func returnPoint(date: Date, value: Double, color: Color) -> some ChartContent {
    PointMark(x: .value(L10n.text("Date"), date), y: .value(L10n.text("Return"), value))
      .foregroundStyle(color)
      .symbolSize(48)
  }
}

@MainActor package func metricDetail(_ title: String, _ value: String) -> some View {
  VStack(alignment: .leading, spacing: 4) {
    Text(title).font(.caption).foregroundStyle(.secondary)
    FinancialValue(value).font(.subheadline.weight(.semibold)).monospacedDigit()
  }.accessibilityElement(children: .combine)
}
