import PaymentsState
import AppContracts
import AppPresentation
import Charts
import Foundation
import SwiftUI

package struct PaymentsChart: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let matrix: PaymentMatrix
  package let grouping: PaymentGrouping
  package let currency: String
  package let cumulative: Bool
  private let showsInspectionHint: Bool
  @State private var barSelection = ChartSelection<Date>()
  @State private var cumulativeSelection = ChartSelection<Int>()

  package static func plotHeight(cumulative: Bool) -> CGFloat { cumulative ? 263 : 253 }

  private struct Point: Identifiable {
    let period: PaymentPeriod
    let cell: PaymentCell
    let amount: Double
    let year: Int
    let index: Int
    var id: String { period.id }
  }

  private var points: [Point] {
    let calendar = WorkbenchFormat.calendar
    var running: [Int: PaymentCell] = [:]
    return matrix.periods.compactMap { period in
      let year = calendar.component(.year, from: period.start)
      var cell = matrix.totals[period.id] ?? .zero
      if cumulative {
        cell = (running[year] ?? .zero).adding(cell)
        running[year] = cell
      }
      guard let amount = cell.decimal else { return nil }
      let value = NSDecimalNumber(decimal: amount).doubleValue
      guard value.isFinite else { return nil }
      return Point(
        period: period, cell: cell, amount: value, year: year,
        index: calendar.component(grouping.component, from: period.start))
    }
  }

  package var body: some View {
    FinancialContent(minHeight: Self.plotHeight(cumulative: cumulative)) { chartBody }
      .onChange(of: hidesFinancialValues) { _, _ in resetSelection() }
  }

  @ViewBuilder private var chartBody: some View {
    let points = points
    let unknown = matrix.totals.values.filter { $0 == .unknown }.count
    VStack(alignment: .leading, spacing: 9) {
      if points.isEmpty {
        EmptyPanel(
          cumulative
            ? L10n.text("No Cumulative Amounts Available")
            : L10n.text("Payments Without a Valued Amount"),
          L10n.text("The payment matrix and notes show the missing values."),
          symbol: "chart.bar")
      } else if points.count > 900 {
        EmptyPanel(
          L10n.text("Too Many Periods for a Chart"),
          L10n.text("Choose a broader grouping or a shorter reporting period."),
          symbol: "chart.bar")
      } else if cumulative {
        cumulativeChart(points)
      } else {
        bars(points)
      }
      if unknown > 0 {
        Text(L10n.text("%@ periods with missing amounts.", String(unknown)))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .onChange(of: grouping) { _, _ in resetSelection() }
    .onChange(of: cumulative) { _, _ in resetSelection() }
    .onChange(of: matrix.periods.first?.id) { _, _ in resetSelection() }
    .onChange(of: matrix.periods.last?.id) { _, _ in resetSelection() }
  }

  private func resetSelection() {
    barSelection.reset()
    cumulativeSelection.reset()
  }

  @ViewBuilder private func bars(_ points: [Point]) -> some View {
    let calendar = WorkbenchFormat.calendar
    let periods = matrix.periods
    let selected = periods.first { $0.start == barSelection.value }
    let selectedCell = selected.map { matrix.totals[$0.id] ?? .zero }
    #if os(iOS)
    let desiredTicks = 4
    #else
    let desiredTicks = 6
    #endif
    let tickStep = max(1, (periods.count + desiredTicks - 1) / desiredTicks)
    let ticks = periods.indices.filter { $0.isMultiple(of: tickStep) }.compactMap {
      center(of: periods[$0], calendar: calendar)
    }
    if let first = periods.first?.start, let last = periods.last?.start,
      let end = calendar.dateInterval(of: grouping.component, for: last)?.end
    {
      Chart {
        ForEach(points) { point in
          let color = WorkbenchChartStyle.signedColor(isNegative: point.amount < 0)
          BarMark(
            x: .value(
              L10n.text("Period"), point.period.start, unit: grouping.component,
              calendar: calendar),
            y: .value(L10n.text("Amount"), point.amount)
          )
          .foregroundStyle(WorkbenchChartStyle.barGradient(color, isNegative: point.amount < 0))
          .cornerRadius(3)
          .opacity(selected == nil || selected?.id == point.id ? 1 : 0.40)
          .accessibilityLabel(point.period.label)
          .accessibilityValue(point.cell.formatted(currency))
        }
        if let selected, let center = center(of: selected, calendar: calendar) {
          ChartSelectionRule(date: center)
        }
      }
      .chartXScale(domain: first...end)
      .chartPointerSelection($barSelection) { proxy, location, _ in
        guard let date = proxy.value(atX: location.x, as: Date.self),
          let period = calendar.dateInterval(of: grouping.component, for: date)?.start,
          period >= first, period <= last
        else { return nil }
        return period
      }
      .chartXAxis {
        AxisMarks(values: ticks) { tick in
          if let date = tick.as(Date.self) {
            AxisValueLabel { Text(grouping.label(date)) }
          }
        }
      }
      .workbenchValueAxis()
      .chartYAxisLabel(currency)
      .frame(height: Self.plotHeight(cumulative: false))
      .accessibilityLabel(L10n.text("Payment History"))
      if showsInspectionHint || selected != nil {
        ChartDetailStrip(
          title: selected?.label,
          values: selectedCell.map { cell in
            let color = cell.decimal.map { WorkbenchChartStyle.signedColor(isNegative: $0 < 0) }
            return [
              ChartDetailValue(
                label: L10n.text("Total", key: "report.sum"), value: cell.formatted(currency),
                color: color ?? .secondary
              )
            ]
          } ?? [])
      }
    }
  }

  private func center(of period: PaymentPeriod, calendar: Calendar) -> Date? {
    calendar.dateInterval(of: grouping.component, for: period.start).map {
      $0.start.addingTimeInterval($0.duration / 2)
    }
  }

  @ViewBuilder private func cumulativeChart(_ points: [Point]) -> some View {
    let lastIndex = grouping == .month ? 12 : 4
    let indices = Array(1...lastIndex)
    #if os(iOS)
    let tickIndices = lastIndex == 12 ? [1, 3, 5, 7, 9, 11] : indices
    #else
    let tickIndices = indices
    #endif
    let years = Array(Set(points.map(\.year))).sorted()
    let yearLabels = years.map(String.init)
    let colors = years.indices.map(WorkbenchChartStyle.seriesColor(at:))
    let colorsByYear = Dictionary(uniqueKeysWithValues: zip(years, colors))
    let selected = cumulativeSelection.value
    Chart {
      ForEach(points) { point in
        LineMark(
          x: .value(L10n.text("Period"), point.index),
          y: .value(L10n.text("Cumulative"), point.amount),
          series: .value(L10n.text("Year"), String(point.year))
        )
        .foregroundStyle(by: .value(L10n.text("Year"), String(point.year)))
        .lineStyle(WorkbenchChartStyle.lineStroke)
        .symbol(.circle)
        .symbolSize(18)
        .accessibilityLabel(point.period.label)
        .accessibilityValue(point.cell.formatted(currency))

        if point.index == selected {
          PointMark(
            x: .value(L10n.text("Period"), point.index),
            y: .value(L10n.text("Cumulative"), point.amount)
          )
          .foregroundStyle(colorsByYear[point.year] ?? WorkbenchChartStyle.primary)
          .symbolSize(44)
          .zIndex(2)
          .accessibilityHidden(true)
        }
      }
      if let selected {
        RuleMark(x: .value(L10n.text("Selection"), selected))
          .foregroundStyle(.secondary.opacity(0.55))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          .accessibilityHidden(true)
      }
    }
    .chartForegroundStyleScale(domain: yearLabels, range: colors)
    .chartXScale(domain: 1...lastIndex, range: .plotDimension(padding: 6))
    .chartPointerSelection($cumulativeSelection) { proxy, location, _ in
      guard let value = proxy.value(atX: location.x, as: Double.self),
        let index = Int(exactly: value.rounded()), indices.contains(index)
      else { return nil }
      return index
    }
    .chartXAxis {
      AxisMarks(values: tickIndices) { tick in
        if let index = tick.as(Int.self) {
          AxisValueLabel { Text(cumulativeLabel(index)) }
        }
      }
    }
    .workbenchValueAxis()
    .chartYAxisLabel(currency)
    .frame(height: Self.plotHeight(cumulative: true))
    .accessibilityLabel(L10n.text("Cumulative Payments by Year"))
    let selectedPoints = points.filter { $0.index == selected }
    if showsInspectionHint || selected != nil {
      ChartDetailStrip(
        title: selected.map(cumulativeLabel),
        values: selectedPoints.map {
          ChartDetailValue(
            label: String($0.year), value: $0.cell.formatted(currency),
            color: colorsByYear[$0.year] ?? WorkbenchChartStyle.primary)
        })
    }
  }

  private func cumulativeLabel(_ index: Int) -> String {
    if grouping == .quarter { return "Q\(index)" }
    let month = WorkbenchFormat.calendar.date(
      from: DateComponents(year: 2000, month: index, day: 1))
    return month?.formatted(.dateTime.month(.abbreviated).locale(AppLanguage.current.locale)) ?? ""
  }

  package init(matrix: PaymentMatrix, grouping: PaymentGrouping, currency: String, cumulative: Bool,
               showsInspectionHint: Bool = true) {
    self.matrix = matrix
    self.grouping = grouping
    self.currency = currency
    self.cumulative = cumulative
    self.showsInspectionHint = showsInspectionHint
  }
}
