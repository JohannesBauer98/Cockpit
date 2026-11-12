import AppContracts
import AppPresentation
import Charts
import Foundation
import PortfolioCore
import SwiftUI

package struct PriceHistoryChart: View {
  package struct Point: Identifiable {
    package let date: Date
    package let value: Double
    package let detail: String
    package var id: Date { date }

    package init(date: Date, value: Double, detail: String) {
      self.date = date
      self.value = value
      self.detail = detail
    }
  }

  package let points: [Point]
  package let valueLabel: String
  package let chartLabel: String
  package let height: CGFloat
  private let allowsTouchScrubbing: Bool
  private let inspectedDate: Binding<Date?>?
  @State private var selection = ChartSelection<Date>()

  package var body: some View {
    if let first = points.first, let last = points.last {
      let dates = points.map(\.date)
      let selected = selection.value.flatMap { date in points.first { $0.date == date } }
      let baseline = points.map(\.value).min() ?? first.value
      let calendar = WorkbenchFormat.calendar
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(points) { point in
            if points.count > 1 {
              AreaMark(
                x: .value(L10n.text("Date"), point.date),
                yStart: .value(L10n.text("Lower bound"), baseline),
                yEnd: .value(valueLabel, point.value)
              )
              .foregroundStyle(WorkbenchChartStyle.areaGradient())
              .accessibilityHidden(true)
              LineMark(
                x: .value(L10n.text("Date"), point.date), y: .value(valueLabel, point.value)
              )
              .foregroundStyle(WorkbenchChartStyle.primary)
              .lineStyle(WorkbenchChartStyle.lineStroke)
              .accessibilityValue(point.detail)
            } else {
              PointMark(
                x: .value(L10n.text("Date"), point.date), y: .value(valueLabel, point.value)
              )
              .foregroundStyle(WorkbenchChartStyle.primary)
              .accessibilityValue(point.detail)
            }
          }
          if let selected {
            ChartSelectionRule(date: selected.date)
            PointMark(
              x: .value(L10n.text("Date"), selected.date), y: .value(valueLabel, selected.value)
            )
            .foregroundStyle(WorkbenchChartStyle.primary)
            .symbolSize(48)
            .accessibilityHidden(true)
          }
        }
        .chartPointerSelection($selection, allowsTouchScrubbing: allowsTouchScrubbing) { proxy, point, _ in
          nearestChartValue(to: proxy.value(atX: point.x, as: Date.self), in: dates)
        }
        .workbenchDateAxis(
          spansYears: !calendar.isDate(first.date, equalTo: last.date, toGranularity: .year)
        )
        .workbenchValueAxis {
          $0.formatted(.number.precision(.fractionLength(0...6)).locale(WorkbenchFormat.locale))
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: height)
        .accessibilityLabel(chartLabel)
        .accessibilityIdentifier("chart.price-history.plot")

        ChartDetailStrip(
          title: inspectedDate == nil ? selected.map { WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0.date)) } : nil,
          values: inspectedDate == nil ? selected.map {
            [.init(label: valueLabel, value: $0.detail, color: WorkbenchChartStyle.primary)]
          } ?? [] : [], allowsTouchScrubbing: allowsTouchScrubbing)
      }
      .onChange(of: selection.value) { _, date in inspectedDate?.wrappedValue = date }
      .onChange(of: first.date) { _, _ in selection.reset() }
      .onChange(of: last.date) { _, _ in selection.reset() }
    } else {
      EmptyPanel(
        L10n.text("No quote history"), L10n.text("Quotes available for valuation appear here."),
        symbol: "chart.xyaxis.line")
    }
  }

  package init(points: [Point], valueLabel: String, chartLabel: String, height: CGFloat,
               allowsTouchScrubbing: Bool = false, inspectedDate: Binding<Date?>? = nil) {
    self.points = points
    self.valueLabel = valueLabel
    self.chartLabel = chartLabel
    self.height = height
    self.allowsTouchScrubbing = allowsTouchScrubbing
    self.inspectedDate = inspectedDate
  }
}
