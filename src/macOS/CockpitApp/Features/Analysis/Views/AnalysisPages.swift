import AnalysisState
import AppContracts
import AppPresentation
import Charts
import DesignSystem
import DesktopPortfolioControls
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

package struct PerformancePage<Document: ObservableObject & DocumentReading, ProfilesEditor: View>: View {
  @ObservedObject private var reading: Document
  @ObservedObject private var settings: ReportSettings
  @ObservedObject private var calculator: OverviewCalculator
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  package let onSecurity: (String) -> Void
  package let edit: (PortfolioCore.Transaction) -> Void
  private let profilesEditor: (String?, @escaping (ChartProfile?) -> Void) -> ProfilesEditor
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

  private var benchmarks: [Security] { visibility.securities(in: reading.document) }
  private var selectedBenchmark: String {
    benchmarks.contains { $0.id == benchmarkId } ? benchmarkId : ""
  }
  private var key: AnalysisKey {
    AnalysisKey(reading, options: settings.options, scope: settings.reportScopeSelection,
      selection: tab.rawValue + selectedBenchmark)
  }
  private var pending: Bool { completed != key }

  package var body: some View {
    PageTitle(
      title: "Performance",
      subtitle: L10n.text("Performance, returns and income in the selected period.")
    ) {
      ReportScopePicker(document: reading.document, scope: $settings.reportScopeSelection)
    }
    HStack {
      Picker(L10n.text("Analysis"), selection: $tab) {
        ForEach(AnalysisTab.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 385)
      Spacer()
    }
    DataWarnings(
      title: L10n.text("Valuation Notes"), messages: valuationWarnings(calculator.overview))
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
      .onChange(of: reading.documentIdentity) { _, _ in profileId = "" }
  }

  private var returnsPanel: some View {
    let overview = calculator.overview
    let isLoading = previewsReportLoading || (calculator.busy && overview == nil)
    return Group {
      PerformanceProfilePanel(document: reading, settings: settings, overview: overview,
        isLoading: isLoading, selection: $profileId, profilesEditor: profilesEditor)
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 145), spacing: 10), count: 3),
        spacing: 10
      ) {
        MetricCard(
          title: L10n.text("Internal Rate of Return"),
          value: WorkbenchFormat.percent(overview?.irr, signed: true),
          detail: L10n.text("Money-Weighted Return"), symbol: "chart.xyaxis.line", featured: true,
          masksValue: false, isLoading: isLoading)
        MetricCard(
          title: L10n.text("Time-Weighted Rate of Return"),
          value: WorkbenchFormat.percent(overview?.twr, signed: true),
          detail: L10n.text("Adjusted for external cash flows"), symbol: "waveform.path",
          masksValue: false, isLoading: isLoading)
        MetricCard(
          title: L10n.text("Cost Basis", key: "security.costBasisValue"),
          value: WorkbenchFormat.money(
            overview?.invested, overview?.baseCurrency ?? reading.document.baseCurrency),
          detail: L10n.text("Open positions as of the valuation date"), symbol: "wallet.bifold",
          isLoading: isLoading)
      }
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
          columns: [GridItem(.adaptive(minimum: 220), spacing: 20)], alignment: .leading,
          spacing: 16
        ) {
          VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Value & flows")).font(.subheadline.weight(.semibold))
            metricDetail(L10n.text("Opening Value"), WorkbenchFormat.money(value.startValue, value.currency))
            metricDetail(L10n.text("Closing Value"), WorkbenchFormat.money(value.endValue, value.currency))
            metricDetail(L10n.text("Net External Inflows"), WorkbenchFormat.money(value.netExternalFlows, value.currency))
          }
          VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Income & costs")).font(.subheadline.weight(.semibold))
            metricDetail(L10n.text("Gross Income"), WorkbenchFormat.money(value.earningsGross, value.currency))
            metricDetail(L10n.text("Fees"), WorkbenchFormat.money(value.fees, value.currency))
            metricDetail(L10n.text("Taxes"), WorkbenchFormat.money(value.taxes, value.currency))
          }
          VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Market movements")).font(.subheadline.weight(.semibold))
            metricDetail(L10n.text("Realised Capital Gains"), WorkbenchFormat.money(value.realizedGain, value.currency))
            metricDetail(L10n.text("Unrealised Capital Gains"), WorkbenchFormat.money(value.unrealizedGain, value.currency))
            metricDetail(L10n.text("Currency Effect"), WorkbenchFormat.money(value.currencyGain, value.currency))
            metricDetail(L10n.text("Asset and Currency Effect"), WorkbenchFormat.money(value.investmentAndCurrencyChange, value.currency))
          }
        }
        DataWarnings(title: L10n.text("Notes"), messages: value.warnings)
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
          PeriodPicker(settings: settings)
        }.padding([.horizontal, .top], 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else if income.isEmpty {
          EmptyPanel(
            L10n.text("No Income in This Period"),
            L10n.text("Change the period or reporting scope."))
        } else {
          if case .group = settings.reportScopeSelection {
            Text(
              L10n.text(
                "Amounts reflect group weights. Editing opens the original transaction.")
            )
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
          }
          BookingTable(rows: income, document: reading.document) { row in
            if let original = originalReportBooking(row, in: reading.document) {
              edit(original)
            }
          }
        }
      }
    }
  }

  @ViewBuilder private var riskPanel: some View {
    let overview = calculator.overview
    let result = calculateRisk(overview?.timeline ?? [])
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
    RiskReturnPanel(document: reading, settings: settings, overview: overview,
      isCalculatingOverview: calculator.busy, portfolioRisk: result, onSecurity: onSecurity)
  }

  private var securityPanel: some View {
    let securities = visibility.visibleSecurityIDs(in: reading.document)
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
        ChartPanelHeader {
          PanelTitle(
            L10n.text("Security Performance"),
            L10n.text("Return and income by security"))
        } controls: {
          HStack(spacing: 8) {
            SearchField(placeholder: L10n.text("Search for a security"), value: $search)
            PeriodPicker(settings: settings)
          }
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
            PeriodPicker(settings: settings)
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
        } else if !pending, let benchmark {
          HStack(spacing: 20) {
            metricDetail(
              L10n.text("Benchmark Return in Period"),
              WorkbenchFormat.percent(benchmark.changePercent, signed: true))
            metricDetail(
              L10n.text("Annualized Benchmark Return"),
              WorkbenchFormat.percent(benchmark.annualizedReturnPercent, signed: true))
            metricDetail(
              L10n.text("Portfolio, Time-Weighted"),
              WorkbenchFormat.percent(calculator.overview?.twr, signed: true)
            )
          }
          FinancialContent(minHeight: 215) {
            BenchmarkChart(
              benchmark: benchmark, portfolio: calculator.overview?.timeline ?? []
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
    let request = ReportAnalysisRequest(document: reading.document, scope: key.scope, options: key.options)
    let selection = tab
    let securityId = selectedBenchmark
    failure = nil
    do {
      switch selection {
      case .returns:
        let value = try await calculateReport {
          let context = try request.prepare()
          return try calculateAttribution(
            context.document, options: reportOptionsWithStart(context))
        }
        guard !Task.isCancelled, key == self.key else { return }
        attribution = value
      case .securities:
        let value = try await calculateReport {
          let context = try request.prepare()
          return try calculateSecurityPerformance(
            context.document, options: reportOptionsWithStart(context))
        }
        guard !Task.isCancelled, key == self.key else { return }
        items = value
      case .benchmark:
        benchmark = nil
        if !securityId.isEmpty {
          let value = try await calculateReport {
            try benchmarkReport(request, securityId: securityId)
          }
          guard !Task.isCancelled, key == self.key else { return }
          benchmark = value
        }
      case .income:
        let value = try await calculateReport { reportIncomeBookings(try request.prepare()) }
        guard !Task.isCancelled, key == self.key else { return }
        income = value
      case .risk: break
      }
    } catch {
      guard !Task.isCancelled, key == self.key else { return }
      failure = error.localizedDescription
      attribution = nil
      items = []
      income = []
    }
    if !Task.isCancelled, key == self.key { completed = key }
  }

  package init(
    document: Document, settings: ReportSettings, calculator: OverviewCalculator,
    onSecurity: @escaping (String) -> Void, edit: @escaping (PortfolioCore.Transaction) -> Void,
    initialTab: AnalysisTab = .returns,
    profilesEditor: @escaping (String?, @escaping (ChartProfile?) -> Void) -> ProfilesEditor
  ) {
    reading = document
    self.settings = settings
    self.calculator = calculator
    self.onSecurity = onSecurity
    self.edit = edit
    self.profilesEditor = profilesEditor
    _tab = State(initialValue: initialTab)
  }
}

private struct PerformanceProfilePanel<Document: ObservableObject & DocumentReading, ProfilesEditor: View>: View {
  @ObservedObject private var reading: Document
  @ObservedObject private var settings: ReportSettings
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Binding private var selection: String
  private let overview: Overview?
  private let isLoading: Bool
  private let profilesEditor: (String?, @escaping (ChartProfile?) -> Void) -> ProfilesEditor
  @State private var rendered: DashboardReportResult?
  @State private var completed: AnalysisKey?
  @State private var showingProfiles = false
  private let plotHeight: CGFloat = 230

  private var profiles: [ChartProfile] {
    DashboardChartCatalog(reading.document.chartProfiles).profiles(isReturn: true)
  }

  private var profileId: String? {
    profiles.first { $0.id == selection }?.id ?? profiles.first?.id
  }

  private var key: AnalysisKey {
    AnalysisKey(reading, options: settings.options, scope: settings.reportScopeSelection,
      selection: profileId ?? "")
  }

  var body: some View {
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
          if isLoading {
            ChartLoadingPlaceholder(height: plotHeight)
          } else {
            WealthChart(
              points: overview?.timeline ?? [],
              currency: overview?.baseCurrency ?? reading.document.baseCurrency,
              returnSeries: true, chartHeight: plotHeight)
          }
        } else {
          if completed != key {
            ChartLoadingPlaceholder(height: plotHeight, legendItems: 3)
          } else if let rendered {
            switch rendered.report {
            case .chart(let output, let isReturn):
              DashboardSeriesChart(
                output: output, isReturn: isReturn, currency: reading.document.baseCurrency,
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
      profilesEditor(profileId) { profile in
        if profile?.set == .performance { selection = profile?.id ?? "" }
      }
    }
    .onChange(of: reading.documentIdentity) { _, _ in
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
      PeriodPicker(settings: settings)
    }
    .fixedSize(horizontal: true, vertical: false)
  }

  private func load() async {
    guard let profileId else { return }
    let key = key
    let request = ReportAnalysisRequest(document: reading.document, scope: key.scope, options: key.options)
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

  init(document: Document, settings: ReportSettings, overview: Overview?, isLoading: Bool,
    selection: Binding<String>,
    profilesEditor: @escaping (String?, @escaping (ChartProfile?) -> Void) -> ProfilesEditor
  ) {
    reading = document
    self.settings = settings
    self.overview = overview
    self.isLoading = isLoading
    _selection = selection
    self.profilesEditor = profilesEditor
  }
}

package struct SecurityResult: Identifiable {
  package var id: String { value.securityId }
  package let value: SecurityPerformance

  package init(value: SecurityPerformance) {
    self.value = value
  }
}

@MainActor package func metricDetail(_ title: String, _ value: String) -> some View {
  VStack(alignment: .leading, spacing: 4) {
    Text(title).font(.caption).foregroundStyle(.secondary)
    FinancialValue(value).font(.subheadline.weight(.semibold)).monospacedDigit()
  }.accessibilityElement(children: .combine)
}
