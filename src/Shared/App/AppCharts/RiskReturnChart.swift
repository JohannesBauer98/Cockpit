import AnalysisState
import AppContracts
import AppPresentation
import Charts
import SwiftUI

package struct RiskReturnChart: View {
  package static let plotHeight: CGFloat = 258
  let points: [RiskReturnPoint]
  let measure: RiskMeasure
  let returns: RiskReturnMetric
  let showUnitLine: Bool
  @Binding var selection: ChartSelection<String>

  package init(points: [RiskReturnPoint], measure: RiskMeasure, returns: RiskReturnMetric,
               showUnitLine: Bool, selection: Binding<ChartSelection<String>>) {
    self.points = points
    self.measure = measure
    self.returns = returns
    self.showUnitLine = showUnitLine
    _selection = selection
  }

  @ViewBuilder package var body: some View {
    let maxRisk = points.map(\.volatility).max() ?? 0
    let maxReturn = points.map(\.performance).max() ?? 0
    let extent = min(maxRisk, maxReturn)
    let selected = points.first { $0.id == selection.value }

    Chart {
      if showUnitLine && extent > 0 {
        ForEach([0, extent], id: \.self) { coordinate in
          LineMark(
            x: .value(L10n.text("Risk"), coordinate), y: .value(L10n.text("Return"), coordinate)
          )
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
          .foregroundStyle(.secondary)
        }
      }
      if let selected {
        RuleMark(x: .value(L10n.text("Selected Risk"), selected.volatility))
          .foregroundStyle(.secondary.opacity(0.55))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          .accessibilityHidden(true)
        RuleMark(y: .value(L10n.text("Selected Return"), selected.performance))
          .foregroundStyle(.secondary.opacity(0.55))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          .accessibilityHidden(true)
      }
      ForEach(points) { point in
        let highlighted = selected?.id == point.id
        PointMark(
          x: .value(L10n.text("Risk"), point.volatility),
          y: .value(L10n.text("Return"), point.performance)
        )
        .symbol(symbol(point.series.kind))
        .symbolSize(highlighted ? 124 : (point.series.kind == .portfolio ? 88 : 52))
        .foregroundStyle(Self.color(point.series.kind))
        .opacity(selected == nil || highlighted ? 1 : 0.34)
        .zIndex(highlighted ? 2 : 1)
        .accessibilityLabel("\(point.series.name), \(L10n.legacyText(point.series.kind.rawValue))")
        .accessibilityValue(
          L10n.text(
            "%@ risk, %@ return", String(describing: WorkbenchFormat.percent(point.volatility)),
            String(describing: WorkbenchFormat.percent(point.performance)))
        )
      }
    }
    .chartPointerSelection($selection) { proxy, location, _ in
      nearestPoint(to: location, in: points, proxy: proxy)
    }
    .chartXAxisLabel(L10n.legacyText(measure.rawValue))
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
    .frame(height: Self.plotHeight)
    .accessibilityLabel(L10n.text("Risk and return scatter plot"))
    ChartDetailStrip(
      title: selected?.series.name,
      values: selected.map { point in
        [
          ChartDetailValue(
            label: L10n.legacyText(measure.rawValue),
            value: WorkbenchFormat.percent(point.volatility),
            color: Self.color(point.series.kind)),
          ChartDetailValue(
            label: returns.title, value: WorkbenchFormat.percent(point.performance, signed: true),
            color: Self.color(point.series.kind)),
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

  private func symbol(_ kind: RiskReturnSeries.Kind) -> BasicChartSymbolShape {
    switch kind {
    case .portfolio: .square
    case .security: .circle
    case .benchmark: .diamond
    }
  }

  package static func color(_ kind: RiskReturnSeries.Kind) -> Color {
    switch kind {
    case .portfolio: WorkbenchChartStyle.primary
    case .security: WorkbenchChartStyle.seriesColor(at: 2)
    case .benchmark: WorkbenchChartStyle.muted
    }
  }
}
