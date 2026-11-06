import Charts
import PortfolioCore
import SwiftUI

struct RiskReturnPanel: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let portfolioRisk: RiskMetrics
  let onSecurity: (String) -> Void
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

  var body: some View {
    let portfolio = model.overview.map { overview in
      RiskReturnSeries.portfolio(overview, name: model.reportScopeTitle, risk: portfolioRisk)
    }
    let series = [portfolio].compactMap { $0 } + comparisons.series
    let points = series.compactMap { $0.point(returns: returns, measure: measure) }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          "Risiko und Rendite",
          "Jeder Punkt zeigt die Schwankung und Rendite einer Datenreihe im Berichtszeitraum.")
        HStack(spacing: 14) {
          Picker("Rendite", selection: $returns) {
            ForEach(RiskReturnMetric.allCases) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented).frame(maxWidth: 170)
          Picker("Risikomaß", selection: $measure) {
            ForEach(RiskMeasure.allCases) { Text($0.rawValue).tag($0) }
          }.frame(maxWidth: 205)
          Spacer(minLength: 0)
        }
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 14) { comparisonControls }
          VStack(alignment: .leading, spacing: 7) { comparisonControls }
        }
        if pending || model.busy {
          ProgressView("Datenreihen werden berechnet")
            .frame(maxWidth: .infinity, minHeight: 110)
        } else if points.isEmpty {
          EmptyPanel(
            "Keine Vergleichswerte",
            "Wähle einen Zeitraum mit Kursen und Beständen oder ergänze einen Benchmark.",
            symbol: "chart.dots.scatter")
        } else {
          FinancialContent(minHeight: 258) { chart(points) }
          table(points)
          let unavailable = series.count - points.count
          if unavailable > 0 {
            Text("\(unavailable) Datenreihen ohne vollständige Rendite- oder Risikowerte.")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        if !pending {
          DataWarnings(title: "Hinweise zu Vergleichsreihen", messages: comparisons.warnings)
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
    Toggle("Wertpapiere vergleichen", isOn: $includeSecurities)
    Picker(
      "Benchmark", selection: Binding(get: { selectedBenchmark }, set: { benchmarkId = $0 })
    ) {
      Text("Keiner").tag("")
      ForEach(benchmarks) { security in
        Text(assetStatusLabel(security.name, retired: security.retired)).tag(security.id)
      }
    }.frame(maxWidth: 260)
    Toggle("Einheitsrisikolinie", isOn: $showUnitLine)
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

  @ViewBuilder private func chart(_ points: [RiskReturnPoint]) -> some View {
    let maxRisk = points.map(\.volatility).max() ?? 0
    let maxReturn = points.map(\.performance).max() ?? 0
    let extent = min(maxRisk, maxReturn)
    let selected = points.first { $0.id == selection.value }

    Chart {
      if showUnitLine && extent > 0 {
        ForEach([0, extent], id: \.self) { coordinate in
          LineMark(x: .value("Risiko", coordinate), y: .value("Rendite", coordinate))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(.secondary)
        }
      }
      if let selected {
        RuleMark(x: .value("Ausgewähltes Risiko", selected.volatility))
          .foregroundStyle(.secondary.opacity(0.55))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          .accessibilityHidden(true)
        RuleMark(y: .value("Ausgewählte Rendite", selected.performance))
          .foregroundStyle(.secondary.opacity(0.55))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          .accessibilityHidden(true)
      }
      ForEach(points) { point in
        let highlighted = selected?.id == point.id
        PointMark(
          x: .value("Risiko", point.volatility),
          y: .value("Rendite", point.performance)
        )
        .symbol(symbol(point.series.kind))
        .symbolSize(highlighted ? 124 : (point.series.kind == .portfolio ? 88 : 52))
        .foregroundStyle(color(point.series.kind))
        .opacity(selected == nil || highlighted ? 1 : 0.34)
        .zIndex(highlighted ? 2 : 1)
        .accessibilityLabel("\(point.series.name), \(point.series.kind.rawValue)")
        .accessibilityValue(
          "\(WorkbenchFormat.percent(point.volatility)) Risiko, \(WorkbenchFormat.percent(point.performance)) Rendite"
        )
      }
    }
    .chartPointerSelection($selection) { proxy, location, _ in
      nearestPoint(to: location, in: points, proxy: proxy)
    }
    .chartXAxisLabel(measure.rawValue)
    .chartYAxisLabel(returns.title)
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 6)) { tick in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
        if let number = tick.as(Double.self) {
          AxisValueLabel { Text(WorkbenchFormat.percent(number)) }
        }
      }
    }
    .workbenchValueAxis { WorkbenchFormat.percent($0) }
    .frame(height: 258)
    .accessibilityLabel("Risiko-Rendite-Streudiagramm")
    ChartDetailStrip(
      title: selected?.series.name,
      values: selected.map { point in
        [
          ChartDetailValue(
            label: measure.rawValue, value: WorkbenchFormat.percent(point.volatility),
            color: color(point.series.kind)),
          ChartDetailValue(
            label: returns.title, value: WorkbenchFormat.percent(point.performance, signed: true),
            color: color(point.series.kind))
        ]
      } ?? [])
  }

  private func nearestPoint(
    to location: CGPoint, in points: [RiskReturnPoint], proxy: ChartProxy
  ) -> String? {
    var nearest: String?
    var bestDistance = CGFloat(14 * 14)
    // The last drawn point is visible when two marks overlap exactly.
    for point in points.reversed() {
      guard let x = proxy.position(forX: point.volatility),
        let y = proxy.position(forY: point.performance)
      else { continue }
      let dx = x - location.x
      let dy = y - location.y
      let distance = dx * dx + dy * dy
      if distance < bestDistance {
        nearest = point.id
        bestDistance = distance
      }
    }
    return nearest
  }

  private func table(_ points: [RiskReturnPoint]) -> some View {
    let ordered = points.sorted { left, right in
      if hidesFinancialValues {
        return left.series.name.localizedStandardCompare(right.series.name) == .orderedAscending
      }
      return left.volatility < right.volatility
    }
    return Table(ordered) {
      TableColumn("Datenreihe") { point in
        if let id = point.series.securityId {
          Button(point.series.name) { onSecurity(id) }.buttonStyle(.link).lineLimit(1)
        } else {
          Text(point.series.name)
        }
      }.width(min: 140, ideal: 220)
      TableColumn("Art") { point in
        Text(point.series.kind.rawValue).foregroundStyle(color(point.series.kind))
      }.width(min: 70, ideal: 90)
      TableColumn(measure.rawValue) { point in
        FinancialValue(WorkbenchFormat.percent(point.volatility)).monospacedDigit()
      }.width(min: 96, ideal: 116)
      TableColumn(returns.title) { point in
        FinancialValue(WorkbenchFormat.percent(point.performance, signed: true)).monospacedDigit()
      }.width(min: 100, ideal: 140)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(points.count, rowHeight: 26, maxHeight: 245))
  }

  private func symbol(_ kind: RiskReturnSeries.Kind) -> BasicChartSymbolShape {
    switch kind {
    case .portfolio: .square
    case .security: .circle
    case .benchmark: .diamond
    }
  }

  private func color(_ kind: RiskReturnSeries.Kind) -> Color {
    switch kind {
    case .portfolio: WorkbenchChartStyle.primary
    case .security: WorkbenchChartStyle.seriesColor(at: 2)
    case .benchmark: WorkbenchChartStyle.muted
    }
  }
}
