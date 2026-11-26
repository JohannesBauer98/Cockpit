import AppContracts
import AppPresentation
import Charts
import Foundation
import PortfolioCore
import SwiftUI

package struct WealthChart: View {
  package let points: [TimelinePoint]
  package let currency: String
  package var returnSeries = false
  package var showCapital = true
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
    let plottedPoints = returnSeries ? points.filter { $0.returnPercent?.isFinite == true } : points
    let scale =
      masksAmounts
      ? chartTrendScale(
        plottedPoints.lazy.flatMap { showCapital ? [$0.value, $0.invested] : [$0.value] })
      : 1
    let dates = plottedPoints.compactMap { WorkbenchFormat.day($0.date) }
    let selectedPoint = selection.value.map(WorkbenchFormat.iso).flatMap { day in
      plottedPoints.first { $0.date == day }
    }
    let spansYears = plottedPoints.first?.date.prefix(4) != plottedPoints.last?.date.prefix(4)
    if plottedPoints.isEmpty {
      EmptyPanel(
        L10n.text("No Valuation Series Available"),
        L10n.text("Complete valuation data is unavailable for this period."),
        symbol: "chart.xyaxis.line")
    } else {
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(plottedPoints, id: \.date) { point in
            if let day = WorkbenchFormat.day(point.date) {
              if returnSeries, let change = point.returnPercent {
                LineMark(
                  x: .value(L10n.text("Date"), day), y: .value(L10n.text("Return"), change)
                )
                .foregroundStyle(WorkbenchChartStyle.primary)
                .lineStyle(WorkbenchChartStyle.lineStroke)
                if plottedPoints.count == 1 || point.date == selectedPoint?.date {
                  PointMark(
                    x: .value(L10n.text("Date"), day), y: .value(L10n.text("Return"), change)
                  )
                  .foregroundStyle(WorkbenchChartStyle.primary)
                }
              } else if !returnSeries {
                AreaMark(
                  x: .value(L10n.text("Date"), day), y: .value(valueLabel, point.value / scale),
                  series: .value(L10n.text("Series"), valueLabel)
                )
                .interpolationMethod(carriesBalanceForward ? .stepEnd : .linear)
                .foregroundStyle(WorkbenchChartStyle.areaGradient())
                LineMark(
                  x: .value(L10n.text("Date"), day), y: .value(valueLabel, point.value / scale),
                  series: .value(L10n.text("Series"), valueLabel)
                )
                .interpolationMethod(carriesBalanceForward ? .stepEnd : .linear)
                .foregroundStyle(WorkbenchChartStyle.primary)
                .lineStyle(WorkbenchChartStyle.lineStroke)
                if plottedPoints.count == 1 || point.date == selectedPoint?.date {
                  PointMark(
                    x: .value(L10n.text("Date"), day), y: .value(valueLabel, point.value / scale)
                  )
                  .foregroundStyle(WorkbenchChartStyle.primary)
                }
                if showCapital {
                  LineMark(
                    x: .value(L10n.text("Date"), day),
                    y: .value(L10n.text("Capital"), point.invested / scale),
                    series: .value(L10n.text("Series"), L10n.text("Capital"))
                  )
                  .foregroundStyle(WorkbenchChartStyle.muted)
                  .lineStyle(WorkbenchChartStyle.comparisonStroke)
                }
              }
            }
          }
          if let point = selectedPoint, let date = WorkbenchFormat.day(point.date) {
            ChartSelectionRule(date: date)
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
            title: selectedPoint.map { WorkbenchFormat.dayLabel($0.date) },
            values: masksAmounts ? [] : selectedPoint.map(detailValues) ?? [],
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
    self.points = points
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
