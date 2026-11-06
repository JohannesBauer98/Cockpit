import Charts
import Foundation
import SwiftUI

struct PaymentsChart: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let matrix: PaymentMatrix
  let grouping: PaymentGrouping
  let currency: String
  let cumulative: Bool
  @State private var barSelection = ChartSelection<Date>()
  @State private var cumulativeSelection = ChartSelection<Int>()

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

  var body: some View {
    FinancialContent(minHeight: cumulative ? 263 : 253) { chartBody }
      .onChange(of: hidesFinancialValues) { _, _ in resetSelection() }
  }

  @ViewBuilder private var chartBody: some View {
    let points = points
    let unknown = matrix.totals.values.filter { $0 == .unknown }.count
    VStack(alignment: .leading, spacing: 9) {
      if points.isEmpty {
        EmptyPanel(
          cumulative ? "Keine kumulierten Beträge verfügbar" : "Zahlungen ohne bewertbaren Betrag",
          "Die Zahlungsmatrix und die Hinweise zeigen die fehlenden Werte.",
          symbol: "chart.bar")
      } else if points.count > 900 {
        EmptyPanel(
          "Zu viele Zeiträume für ein Diagramm",
          "Wähle eine gröbere Gruppierung oder einen kürzeren Berichtszeitraum.",
          symbol: "chart.bar")
      } else if cumulative {
        cumulativeChart(points)
      } else {
        bars(points)
      }
      if unknown > 0 {
        Text("\(unknown) Zeiträume mit fehlenden Beträgen.")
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
    let tickStep = max(1, (periods.count + 5) / 6)
    let ticks = periods.indices.filter { $0.isMultiple(of: tickStep) }.compactMap {
      center(of: periods[$0], calendar: calendar)
    }
    if let first = periods.first?.start, let last = periods.last?.start,
      let end = calendar.dateInterval(of: grouping.component, for: last)?.end
    {
      Chart {
        ForEach(points) { point in
          let color = point.amount < 0 ? WorkbenchStyle.negative : WorkbenchStyle.teal
          BarMark(
            x: .value("Zeitraum", point.period.start, unit: grouping.component, calendar: calendar),
            y: .value("Betrag", point.amount)
          )
          .foregroundStyle(
            .linearGradient(
              colors: [color, color.opacity(0.58)],
              startPoint: point.amount < 0 ? .bottom : .top,
              endPoint: point.amount < 0 ? .top : .bottom)
          )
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
      .frame(height: 253)
      .accessibilityLabel("Zahlungsverlauf")
      ChartDetailStrip(
        title: selected?.label,
        values: selectedCell.map { cell in
          let color = cell.decimal.map { $0 < 0 ? WorkbenchStyle.negative : WorkbenchStyle.teal }
          return [
            ChartDetailValue(
              label: "Summe", value: cell.formatted(currency), color: color ?? .secondary)
          ]
        } ?? [])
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
    let years = Array(Set(points.map(\.year))).sorted()
    let yearLabels = years.map(String.init)
    let colors = years.indices.map { WorkbenchStyle.palette[$0 % WorkbenchStyle.palette.count] }
    let colorsByYear = Dictionary(uniqueKeysWithValues: zip(years, colors))
    let selected = cumulativeSelection.value
    Chart {
      ForEach(points) { point in
        LineMark(
          x: .value("Zeitraum", point.index),
          y: .value("Kumuliert", point.amount),
          series: .value("Jahr", String(point.year))
        )
        .foregroundStyle(by: .value("Jahr", String(point.year)))
        .lineStyle(StrokeStyle(lineWidth: 2.15))
        .symbol(.circle)
        .symbolSize(18)
        .accessibilityLabel(point.period.label)
        .accessibilityValue(point.cell.formatted(currency))

        if point.index == selected {
          PointMark(
            x: .value("Zeitraum", point.index),
            y: .value("Kumuliert", point.amount)
          )
          .foregroundStyle(colorsByYear[point.year] ?? WorkbenchStyle.teal)
          .symbolSize(44)
          .zIndex(2)
          .accessibilityHidden(true)
        }
      }
      if let selected {
        RuleMark(x: .value("Auswahl", selected))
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
      AxisMarks(values: indices) { tick in
        if let index = tick.as(Int.self) {
          AxisValueLabel { Text(cumulativeLabel(index)) }
        }
      }
    }
    .workbenchValueAxis()
    .chartYAxisLabel(currency)
    .frame(height: 263)
    .accessibilityLabel("Zahlungen je Jahr kumuliert")
    let selectedPoints = points.filter { $0.index == selected }
    ChartDetailStrip(
      title: selected.map(cumulativeLabel),
      values: selectedPoints.map {
        ChartDetailValue(
          label: String($0.year), value: $0.cell.formatted(currency),
          color: colorsByYear[$0.year] ?? WorkbenchStyle.teal)
      })
  }

  private func cumulativeLabel(_ index: Int) -> String {
    if grouping == .quarter { return "Q\(index)" }
    let month = WorkbenchFormat.calendar.date(
      from: DateComponents(year: 2000, month: index, day: 1))
    return month?.formatted(.dateTime.month(.abbreviated).locale(WorkbenchFormat.locale)) ?? ""
  }
}
