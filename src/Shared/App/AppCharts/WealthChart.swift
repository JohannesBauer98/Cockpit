import AppContracts
import AppPresentation
import Charts
import Foundation
import PortfolioCore
import SwiftUI

package struct WealthChart: View {
  private struct PlotPoint: Identifiable {
    let day: Date
    let point: TimelinePoint
    var id: String { point.date }
  }

  private let plotPoints: [PlotPoint]
  private let dates: [Date]
  private let pointsByDate: [Date: PlotPoint]
  private let amountScale: Double
  package let currency: String
  private let returnSeries: Bool
  private let showCapital: Bool
  package var valueLabel = L10n.text("Portfolio Value")
  package var chartLabel = L10n.text("Portfolio Value Over Time")
  package var chartHeight: CGFloat = 225
  private let allowsTouchScrubbing: Bool
  private let carriesBalanceForward: Bool
  private let showsInspectionHint: Bool
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var selection = ChartSelection<Date>()

  private var masksAmounts: Bool { hidesFinancialValues && !returnSeries }

  package var body: some View {
    let scale = masksAmounts ? amountScale : 1
    let selectedPoint = selection.value.flatMap { pointsByDate[$0] }
    let spansYears = plotPoints.first?.id.prefix(4) != plotPoints.last?.id.prefix(4)
    if plotPoints.isEmpty {
      EmptyPanel(
        L10n.text("No Valuation Series Available"),
        L10n.text("Complete valuation data is unavailable for this period."),
        symbol: "chart.xyaxis.line")
    } else {
      let dateLabel = L10n.text("Date")
      let returnLabel = L10n.text("Return")
      let seriesLabel = L10n.text("Series")
      let capitalLabel = L10n.text("Capital")
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(plotPoints) { plotPoint in
            let point = plotPoint.point
            let day = plotPoint.day
            if returnSeries, let change = point.returnPercent {
              LineMark(
                x: .value(dateLabel, day), y: .value(returnLabel, change)
              )
              .foregroundStyle(WorkbenchChartStyle.primary)
              .lineStyle(WorkbenchChartStyle.lineStroke)
              if plotPoints.count == 1 || plotPoint.id == selectedPoint?.id {
                PointMark(
                  x: .value(dateLabel, day), y: .value(returnLabel, change)
                )
                .foregroundStyle(WorkbenchChartStyle.primary)
              }
            } else if !returnSeries {
              AreaMark(
                x: .value(dateLabel, day), y: .value(valueLabel, point.value / scale),
                series: .value(seriesLabel, valueLabel)
              )
              .interpolationMethod(carriesBalanceForward ? .stepEnd : .linear)
              .foregroundStyle(WorkbenchChartStyle.areaGradient())
              LineMark(
                x: .value(dateLabel, day), y: .value(valueLabel, point.value / scale),
                series: .value(seriesLabel, valueLabel)
              )
              .interpolationMethod(carriesBalanceForward ? .stepEnd : .linear)
              .foregroundStyle(WorkbenchChartStyle.primary)
              .lineStyle(WorkbenchChartStyle.lineStroke)
              if plotPoints.count == 1 || plotPoint.id == selectedPoint?.id {
                PointMark(
                  x: .value(dateLabel, day), y: .value(valueLabel, point.value / scale)
                )
                .foregroundStyle(WorkbenchChartStyle.primary)
              }
              if showCapital {
                LineMark(
                  x: .value(dateLabel, day),
                  y: .value(capitalLabel, point.invested / scale),
                  series: .value(seriesLabel, capitalLabel)
                )
                .foregroundStyle(WorkbenchChartStyle.muted)
                .lineStyle(WorkbenchChartStyle.comparisonStroke)
              }
            }
          }
          if let selectedPoint {
            ChartSelectionRule(date: selectedPoint.day)
          }
        }
        .chartPointerSelection($selection, allowsTouchScrubbing: allowsTouchScrubbing) { proxy, location, _ in
          nearestChartValue(to: proxy.value(atX: location.x, as: Date.self), in: dates)
        }
        .workbenchDateAxis(spansYears: spansYears)
        .workbenchValueAxis(showLabels: !masksAmounts) { value in
          returnSeries
            ? WorkbenchFormat.percent(value)
            : value.formatted(.number.notation(.compactName).locale(WorkbenchFormat.locale))
        }
        .frame(height: chartHeight)
        .accessibilityLabel(returnSeries ? L10n.text("Time-Weighted Rate of Return") : chartLabel)
        .accessibilityIdentifier("chart.wealth.plot")
        if showsInspectionHint || selectedPoint != nil {
          ChartDetailStrip(
            title: selectedPoint.map { WorkbenchFormat.dayLabel($0.id) },
            values: masksAmounts ? [] : selectedPoint.map { detailValues($0.point) } ?? [],
            allowsTouchScrubbing: allowsTouchScrubbing)
            .accessibilityIdentifier("chart.wealth.detail")
        }
        if !returnSeries && showCapital {
          HStack(spacing: 14) {
            Label(valueLabel, systemImage: "minus").foregroundStyle(WorkbenchChartStyle.primary)
            Label(L10n.text("Starting Value + Net Inflows"), systemImage: "ellipsis")
              .foregroundStyle(
                WorkbenchChartStyle.muted)
          }.font(.caption)
        }
      }
      .onChange(of: dates.first) { _, _ in selection.reset() }
      .onChange(of: dates.last) { _, _ in selection.reset() }
      .onChange(of: returnSeries) { _, _ in selection.reset() }
      .onChange(of: masksAmounts) { _, _ in selection.reset() }
      .onChange(of: currency) { _, _ in selection.reset() }
    }
  }

  private func detailValues(_ point: TimelinePoint) -> [ChartDetailValue] {
    if returnSeries {
      return [
        .init(
          label: L10n.text("Return"),
          value: WorkbenchFormat.percent(point.returnPercent, signed: true),
          color: WorkbenchChartStyle.primary)
      ]
    }
    let value = ChartDetailValue(
      label: valueLabel, value: WorkbenchFormat.money(point.value, currency),
      color: WorkbenchChartStyle.primary)
    guard showCapital else { return [value] }
    return [
      value,
      .init(
        label: L10n.text("Starting Value + Net Inflows"),
        value: WorkbenchFormat.money(point.invested, currency),
        color: WorkbenchChartStyle.muted),
    ]
  }

  package init(
    points: [TimelinePoint], currency: String, returnSeries: Bool = false, showCapital: Bool = true,
    valueLabel: String = L10n.text("Portfolio Value"),
    chartLabel: String = L10n.text("Portfolio Value Over Time"), chartHeight: CGFloat = 225,
    allowsTouchScrubbing: Bool = false, carriesBalanceForward: Bool = false,
    showsInspectionHint: Bool = true
  ) {
    // Hover and touch selection redraw the chart. Prepare date values with the input
    // so those redraws can reuse them for both the marks and the selected point.
    let prepared = points.compactMap { point -> PlotPoint? in
      guard !returnSeries || point.returnPercent?.isFinite == true,
        let day = WorkbenchFormat.day(point.date)
      else { return nil }
      return PlotPoint(day: day, point: point)
    }
    plotPoints = prepared
    dates = prepared.map(\.day)
    pointsByDate = Dictionary(
      prepared.lazy.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
    amountScale = chartTrendScale(
      prepared.lazy.flatMap { showCapital ? [$0.point.value, $0.point.invested] : [$0.point.value] })
    self.currency = currency
    self.returnSeries = returnSeries
    self.showCapital = showCapital
    self.valueLabel = valueLabel
    self.chartLabel = chartLabel
    self.chartHeight = chartHeight
    self.allowsTouchScrubbing = allowsTouchScrubbing
    self.carriesBalanceForward = carriesBalanceForward
    self.showsInspectionHint = showsInspectionHint
  }
}
