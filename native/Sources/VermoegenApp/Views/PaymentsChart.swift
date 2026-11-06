import Charts
import Foundation
import SwiftUI

struct PaymentsChart: View {
  let matrix: PaymentMatrix
  let grouping: PaymentGrouping
  let currency: String
  let cumulative: Bool

  private struct Point: Identifiable {
    let period: PaymentPeriod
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
        period: period, amount: value, year: year,
        index: calendar.component(grouping.component, from: period.start))
    }
  }

  var body: some View {
    FinancialContent(minHeight: cumulative ? 263 : 253) { chartBody }
  }

  @ViewBuilder private var chartBody: some View {
    let points = points
    let unknown = matrix.totals.values.filter { $0 == .unknown }.count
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

  private func bars(_ points: [Point]) -> some View {
    Chart(points) { point in
      BarMark(
        x: .value("Zeitraum", point.period.start, unit: grouping.component),
        y: .value("Betrag", point.amount)
      )
      .foregroundStyle(point.amount < 0 ? Color.red.opacity(0.75) : WorkbenchStyle.teal)
      .accessibilityLabel(point.period.label)
      .accessibilityValue(WorkbenchFormat.money(point.amount, currency))
    }
    .chartYAxisLabel(currency)
    .frame(height: 253)
    .accessibilityLabel("Zahlungsverlauf")
  }

  private func cumulativeChart(_ points: [Point]) -> some View {
    Chart(points) { point in
      LineMark(
        x: .value("Zeitraum", point.index),
        y: .value("Kumuliert", point.amount),
        series: .value("Jahr", String(point.year))
      )
      .foregroundStyle(by: .value("Jahr", String(point.year)))
      .symbol(.circle)
      .accessibilityLabel(point.period.label)
      .accessibilityValue(WorkbenchFormat.money(point.amount, currency))
    }
    .chartXAxis {
      AxisMarks(values: Array(1...(grouping == .month ? 12 : 4))) { tick in
        AxisGridLine()
        if let index = tick.as(Int.self) {
          AxisValueLabel { Text(cumulativeLabel(index)) }
        }
      }
    }
    .chartYAxisLabel(currency)
    .frame(height: 263)
    .accessibilityLabel("Zahlungen je Jahr kumuliert")
  }

  private func cumulativeLabel(_ index: Int) -> String {
    if grouping == .quarter { return "Q\(index)" }
    let month = WorkbenchFormat.calendar.date(
      from: DateComponents(year: 2000, month: index, day: 1))
    return month?.formatted(.dateTime.month(.abbreviated).locale(WorkbenchFormat.locale)) ?? ""
  }
}
