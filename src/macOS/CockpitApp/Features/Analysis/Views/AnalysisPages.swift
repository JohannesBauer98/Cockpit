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
  @Environment(\.previewsReportLoading) private var previewsReportLoading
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
  private static let securityRowHeight: CGFloat = 37

  private var benchmarks: [Security] { visibility.securities(in: model.document) }
  private var selectedBenchmark: String {
    benchmarks.contains { $0.id == benchmarkId } ? benchmarkId : ""
  }
  private var key: AnalysisKey {
    AnalysisKey(model, selection: tab.rawValue + selectedBenchmark)
  }
  private var pending: Bool { previewsReportLoading || completed != key }

  package var body: some View {
    PageTitle(
      title: "Performance",
      subtitle: L10n.text("Performance, returns and income in the selected period.")
    ) {
      ReportScopePicker(model: model)
    }
    HStack {
      Picker(L10n.text("Analysis"), selection: $tab) {
        ForEach(AnalysisTab.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 385)
      Spacer()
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
    let isLoading = previewsReportLoading || (model.busy && overview == nil)
    return Group {
      PerformanceProfilePanel(model: model, selection: $profileId)
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 145), spacing: 10), count: 3),
        spacing: 10
      ) {
        MetricCard(
          title: L10n.text("Internal Rate of Return"),
          value: WorkbenchFormat.percent(overview?.irr, signed: true),
          detail: L10n.text("Money-Weighted Return"), symbol: "chart.xyaxis.line",
          masksValue: false, isLoading: isLoading)
        MetricCard(
          title: L10n.text("Time-Weighted Rate of Return"),
          value: WorkbenchFormat.percent(overview?.twr, signed: true),
          detail: L10n.text("Adjusted for external cash flows"), symbol: "waveform.path",
          masksValue: false, isLoading: isLoading)
        MetricCard(
          title: L10n.text("Cost Basis", key: "security.costBasisValue"),
          value: WorkbenchFormat.money(
            overview?.invested, overview?.baseCurrency ?? model.document.baseCurrency),
          detail: L10n.text("Open positions as of the valuation date"), symbol: "wallet.bifold",
          isLoading: isLoading)
      }
      if pending || attribution != nil {
        attributionPanel(pending ? nil : attribution)
      }
    }
  }

  private func attributionPanel(_ value: PerformanceAttribution?) -> some View {
    let currency = value?.currency ?? model.document.baseCurrency
    func amount(_ title: String, _ amount: String?) -> some View {
      metricDetail(title, WorkbenchFormat.money(amount, currency), loading: value == nil)
    }
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          L10n.text("Performance Contributions"),
          L10n.text("Income, costs and market movements during the period"))
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 220), spacing: 20)], alignment: .leading,
          spacing: 16
        ) {
          VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Value & flows")).font(.subheadline.weight(.semibold))
            amount(L10n.text("Opening Value"), value?.startValue)
            amount(L10n.text("Closing Value"), value?.endValue)
            amount(L10n.text("Net External Inflows"), value?.netExternalFlows)
          }
          VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Income & costs")).font(.subheadline.weight(.semibold))
            amount(L10n.text("Gross Income"), value?.earningsGross)
            amount(L10n.text("Fees"), value?.fees)
            amount(L10n.text("Taxes"), value?.taxes)
          }
          VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Market movements")).font(.subheadline.weight(.semibold))
            amount(L10n.text("Realised Capital Gains"), value?.realizedGain)
            amount(L10n.text("Unrealised Capital Gains"), value?.unrealizedGain)
            amount(L10n.text("Currency Effect"), value?.currencyGain)
            amount(L10n.text("Asset and Currency Effect"), value?.investmentAndCurrencyChange)
          }
        }
        DataWarnings(title: L10n.text("Notes"), messages: value?.warnings ?? [])
      }.padding(14)
    }
  }

  private var incomePanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        ChartPanelHeader {
          PanelTitle(
            L10n.text("Income Transactions"),
            L10n.text("Dividends and interest in the reporting scope"))
        } controls: {
          PeriodPicker(model: model)
        }.padding([.horizontal, .top], 14)
        if pending {
          ReportTableLoading(titles: BookingTable.loadingColumns, rowCount: 6, rowHeight: 36)
        } else if failure != nil {
          EmptyView()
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
    let securities = Dictionary(
      visibility.securities(in: model.document).map { ($0.id, $0) },
      uniquingKeysWith: { first, _ in first })
    let visible = items.filter { securities[$0.securityId] != nil }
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
        ChartPanelHeader {
          PanelTitle(
            L10n.text("Security Performance"),
            L10n.text("Return and income by security"))
        } controls: {
          HStack(spacing: 8) {
            SearchField(placeholder: L10n.text("Search for a security"), value: $search)
            PeriodPicker(model: model)
          }
        }.padding([.horizontal, .top], 14)
        if pending {
          ReportTableLoading(titles: [L10n.text("Security"), L10n.text("Closing Value"),
            L10n.text("Time-Wtd. Return"), L10n.text("IRR"), L10n.text("Dividends"),
            L10n.text("Fees"), L10n.text("Taxes")], rowCount: 6, rowHeight: Self.securityRowHeight)
        } else if failure != nil {
          EmptyView()
        } else if rows.isEmpty {
          EmptyPanel(
            L10n.text("No Security Performance"),
            visible.isEmpty && !items.isEmpty
              ? L10n.text(
                "Show inactive securities under Settings → General.")
              : L10n.text("No metrics are available for this selection."))
        } else {
          securityTable(rows, securities: securities)
        }
        DataWarnings(
          title: L10n.text("Security Performance Notes"),
          messages: visible.flatMap { row in row.warnings.map { "\(row.name): \($0)" } }
        )
        .padding(.horizontal, 14).padding(.bottom, 8)
      }
    }
  }

  private func securityTable(_ rows: [SecurityResult], securities: [String: Security]) -> some View {
    SortableTable(rows) { sort in
      TableColumn(L10n.text("Security"), sortUsing: sort.text("security", { $0.value.name })) { row in
        Button { onSecurity(row.id) } label: {
          HStack {
            SymbolTile(name: row.value.name, code: securities[row.id]?.ticker)
            Text(row.value.name).fontWeight(.medium).lineLimit(1)
          }
        }
        .buttonStyle(.plain)
        .help(row.value.name)
      }.width(min: 170, ideal: 260)
      TableColumn(
        L10n.text("Closing Value"), sortUsing: sort.decimal("closing", { $0.value.endValue })
      ) { row in
        securityAmount(row.value.endValue, currency: row.value.currency).fontWeight(.medium)
      }.width(min: 74, ideal: 100).alignment(.trailing)
      TableColumn(
        L10n.text("Time-Wtd. Return"), sortUsing: sort.number("twr", { $0.value.twr })
      ) { row in
        securityReturn(row.value.twr)
      }.width(min: 80, ideal: 112).alignment(.trailing)
      TableColumn(L10n.text("IRR"), sortUsing: sort.number("irr", { $0.value.irr })) { row in
        securityReturn(row.value.irr)
      }.width(min: 67, ideal: 85).alignment(.trailing)
      TableColumn(
        L10n.text("Dividends"), sortUsing: sort.decimal("dividends", { $0.value.dividends })
      ) { row in
        securityAmount(row.value.dividends, currency: row.value.currency)
      }.width(min: 71, ideal: 92).alignment(.trailing)
      TableColumn(L10n.text("Fees"), sortUsing: sort.decimal("fees", { $0.value.fees })) { row in
        securityAmount(row.value.fees, currency: row.value.currency)
      }.width(min: 62, ideal: 76).alignment(.trailing)
      TableColumn(L10n.text("Taxes"), sortUsing: sort.decimal("taxes", { $0.value.taxes })) { row in
        securityAmount(row.value.taxes, currency: row.value.currency)
      }.width(min: 56, ideal: 70).alignment(.trailing)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: Self.securityRowHeight))
  }

  private func securityAmount(_ amount: String?, currency: String) -> some View {
    FinancialValue(WorkbenchFormat.money(amount, currency))
      .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
  }

  private func securityReturn(_ value: Double?) -> some View {
    Text(WorkbenchFormat.percent(value, signed: true))
      .foregroundStyle(WorkbenchFormat.percentColor(value))
      .monospacedDigit().lineLimit(1)
  }

  private var benchmarkPanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        ChartPanelHeader {
          PanelTitle("Benchmark", L10n.text("Compare with a security’s quote history"))
        } controls: {
          HStack(spacing: 8) {
            Picker(
              L10n.text("Security"),
              selection: Binding(get: { selectedBenchmark }, set: { benchmarkId = $0 })
            ) {
              Text(L10n.text("Select Benchmark")).tag("")
              ForEach(benchmarks) {
                Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
              }
            }.labelsHidden().frame(width: 215)
            PeriodPicker(model: model)
          }
        }
        if pending, !selectedBenchmark.isEmpty {
          HStack(spacing: 20) {
            ForEach([
              L10n.text("Benchmark Return in Period"),
              L10n.text("Annualized Benchmark Return"),
              L10n.text("Portfolio, Time-Weighted"),
            ], id: \.self) { title in
              VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                LoadingBar().frame(height: 17)
              }
            }
          }
          ChartLoadingPlaceholder(height: BenchmarkChart.plotHeight, legendItems: 2)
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
    edit: @escaping (PortfolioCore.Transaction) -> Void, initialTab: AnalysisTab = .returns
  ) {
    self.model = model
    self.onSecurity = onSecurity
    self.edit = edit
    _tab = State(initialValue: initialTab)
  }
}

package struct PerformanceProfilePanel: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Binding package var selection: String
  @State private var rendered: DashboardReportResult?
  @State private var completed: AnalysisKey?
  @State private var showingProfiles = false
  private let plotHeight: CGFloat = 230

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
        ChartPanelHeader {
          PanelTitle(
            L10n.text("Return over Time"),
            L10n.text("Time-weighted return and selected comparisons"))
        } controls: {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
              profileMenu
              profileActions
            }
            VStack(alignment: .leading, spacing: 8) {
              profileMenu
              profileActions
            }
          }
        }
        if previewsReportLoading {
          ChartLoadingPlaceholder(height: plotHeight, legendItems: profiles.isEmpty ? 0 : 3)
        } else if profiles.isEmpty {
          if model.busy && model.overview == nil {
            ChartLoadingPlaceholder(height: plotHeight)
          } else {
            WealthChart(
              points: model.overview?.timeline ?? [],
              currency: model.overview?.baseCurrency ?? model.document.baseCurrency,
              returnSeries: true, chartHeight: plotHeight)
          }
        } else {
          if completed != key {
            ChartLoadingPlaceholder(height: plotHeight, legendItems: 3)
          } else if let rendered {
            switch rendered.report {
            case .chart(let output, let isReturn):
              DashboardSeriesChart(
                output: output, isReturn: isReturn, currency: model.document.baseCurrency,
                height: plotHeight)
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

  @ViewBuilder private var profileMenu: some View {
    if !profiles.isEmpty {
      ChartProfilePicker(profiles: profiles, selection: $selection, compact: true)
        .frame(maxWidth: 225, alignment: .leading)
    }
  }

  private var profileActions: some View {
    HStack(spacing: 8) {
      ChartProfilesButton { showingProfiles = true }
      PeriodPicker(model: model)
    }
    .fixedSize(horizontal: true, vertical: false)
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

@MainActor package func metricDetail(_ title: String, _ value: String, loading: Bool = false) -> some View {
  VStack(alignment: .leading, spacing: 4) {
    Text(title).font(.caption).foregroundStyle(.secondary)
    LoadingValueLabel(isLoading: loading, width: 78, height: 9, loadingLabel: L10n.text("Calculating…")) {
      FinancialValue(value).font(.subheadline.weight(.semibold)).monospacedDigit()
    }
  }.accessibilityElement(children: .combine)
}
