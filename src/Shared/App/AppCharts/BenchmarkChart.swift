import AppContracts
import AppPresentation
import Charts
import PortfolioCore
import SwiftUI

package struct BenchmarkChart: View {
  package static let plotHeight: CGFloat = 215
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
        .frame(height: Self.plotHeight)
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
