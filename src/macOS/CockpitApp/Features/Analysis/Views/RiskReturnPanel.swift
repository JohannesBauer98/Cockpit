import AnalysisState
import AppContracts
import AppInterface
import Charts
import DesktopComponents
import PortfolioCore
import SwiftUI

package struct RiskReturnPanel: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let portfolioRisk: RiskMetrics
  package let onSecurity: (String) -> Void
  @State private var returns: RiskReturnMetric = .twr
  @State private var measure: RiskMeasure = .volatility
  @State private var includeSecurities = true
  @State private var benchmarkId = ""
  @State private var showUnitLine = false
  @State private var comparisons = RiskReturnComparisons()
  @State private var completed: AnalysisKey?
  @State private var selection = ChartSelection<String>()

  private var benchmarks: [Security] {
    visibility.securities(in: model.document).filter { !$0.prices.isEmpty }
  }
  private var selectedBenchmark: String {
    benchmarks.contains { $0.id == benchmarkId } ? benchmarkId : ""
  }
  private var key: AnalysisKey {
    AnalysisKey(
      model,
      selection: "\(includeSecurities)/\(selectedBenchmark)/\(visibility.includes(retired: true))")
  }
  private var pending: Bool { completed != key }

  package var body: some View {
    let portfolio = model.overview.map { overview in
      RiskReturnSeries.portfolio(overview, name: model.reportScopeTitle, risk: portfolioRisk)
    }
    let series = [portfolio].compactMap { $0 } + comparisons.series
    let points = series.compactMap { $0.point(returns: returns, measure: measure) }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        ChartPanelHeader {
          PanelTitle(
            L10n.text("Risk and Return"),
            L10n.text(
              "Each point shows the volatility and return of a series in the reporting period."))
        } controls: {
          HStack(spacing: 8) {
            Picker(L10n.text("Return"), selection: $returns) {
              ForEach(RiskReturnMetric.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().accessibilityLabel(L10n.text("Return"))
            ChartSettingsMenu(selection: L10n.legacyText(measure.rawValue)) {
              Picker(L10n.text("Risk Measure"), selection: $measure) {
                ForEach(RiskMeasure.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
              }
              Divider()
              comparisonControls
            }
            PeriodPicker(model: model)
          }
        }
        if pending || model.busy {
          ChartLoadingPlaceholder(height: RiskReturnChart.plotHeight)
        } else if points.isEmpty {
          EmptyPanel(
            L10n.text("No Comparison Data"),
            L10n.text(
              "Select a period with quotes and holdings or add a benchmark."),
            symbol: "chart.dots.scatter")
        } else {
          FinancialContent(minHeight: RiskReturnChart.plotHeight) {
            RiskReturnChart(points: points, measure: measure, returns: returns,
              showUnitLine: showUnitLine, selection: $selection)
          }
          table(points)
          let unavailable = series.count - points.count
          if unavailable > 0 {
            Text(
              L10n.text(
                "%@ series with incomplete return or risk data.",
                String(describing: unavailable))
            )
            .font(.caption).foregroundStyle(.secondary)
          }
        }
        if !pending {
          DataWarnings(
            title: L10n.text("Comparison Series Notes"), messages: comparisons.warnings)
        }
      }.padding(14)
    }
    .task(id: key) { await load() }
    .onChange(of: key) { _, _ in selection.reset() }
    .onChange(of: returns) { _, _ in selection.reset() }
    .onChange(of: measure) { _, _ in selection.reset() }
    .onChange(of: hidesFinancialValues) { _, _ in selection.reset() }
  }

  @ViewBuilder private var comparisonControls: some View {
    Toggle(L10n.text("Compare Securities"), isOn: $includeSecurities)
    Picker(
      "Benchmark", selection: Binding(get: { selectedBenchmark }, set: { benchmarkId = $0 })
    ) {
      Text(L10n.text("None")).tag("")
      ForEach(benchmarks) { security in
        Text(assetStatusLabel(security.name, retired: security.retired)).tag(security.id)
      }
    }
    Toggle(L10n.text("Unit Risk Line"), isOn: $showUnitLine)
  }

  private func load() async {
    let key = key
    let request = ReportAnalysisRequest(model)
    let includeSecurities = includeSecurities
    let benchmarkId = optional(selectedBenchmark)
    let securityIDs = visibility.visibleSecurityIDs(in: model.document)
    do {
      comparisons = try await calculateReport {
        let context = try request.prepare()
        return loadRiskReturnComparisons(
          context.document, options: reportOptionsWithStart(context),
          includeSecurities: includeSecurities, benchmarkId: benchmarkId,
          securityIDs: securityIDs)
      }
    } catch {
      guard !Task.isCancelled else { return }
      comparisons = RiskReturnComparisons(warnings: [error.localizedDescription])
    }
    if !Task.isCancelled { completed = key }
  }

  private func table(_ points: [RiskReturnPoint]) -> some View {
    let ordered = points.sorted { left, right in
      if hidesFinancialValues {
        return left.series.name.localizedStandardCompare(right.series.name) == .orderedAscending
      }
      return left.volatility < right.volatility
    }
    return SortableTable(ordered) { sort in
      TableColumn(L10n.text("Data Series"), sortUsing: sort.text("series", { $0.series.name })) {
        point in
        if let id = point.series.securityId {
          Button(point.series.name) { onSecurity(id) }.buttonStyle(.link).lineLimit(1)
        } else {
          Text(point.series.name)
        }
      }.width(min: 140, ideal: 220)
      TableColumn(
        L10n.text("Type"),
        sortUsing: sort.text("type", { L10n.legacyText($0.series.kind.rawValue) })
      ) { point in
        Text(L10n.legacyText(point.series.kind.rawValue)).foregroundStyle(RiskReturnChart.color(point.series.kind))
      }.width(min: 70, ideal: 90)
      TableColumn(
        L10n.legacyText(measure.rawValue),
        sortUsing: sort.number("risk", financial: true, { $0.volatility })
      ) { point in
        FinancialValue(WorkbenchFormat.percent(point.volatility)).monospacedDigit()
      }.width(min: 96, ideal: 116)
      TableColumn(
        returns.title, sortUsing: sort.number("return", financial: true, { $0.performance })
      ) { point in
        FinancialValue(WorkbenchFormat.percent(point.performance, signed: true)).monospacedDigit()
      }.width(min: 100, ideal: 140)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(points.count, rowHeight: 26, maxHeight: 245))
  }

  package init(
    model: FeatureModel, portfolioRisk: RiskMetrics, onSecurity: @escaping (String) -> Void
  ) {
    self.model = model
    self.portfolioRisk = portfolioRisk
    self.onSecurity = onSecurity
  }
}
