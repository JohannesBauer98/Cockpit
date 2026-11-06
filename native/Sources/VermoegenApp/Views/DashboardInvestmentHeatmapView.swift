import PortfolioCore
import SwiftUI

struct DashboardInvestmentHeatmapView: View {
  let rows: [InvestmentHeatmapYear]
  let currency: String
  let showAverage: Bool

  private let months = [
    "Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez",
  ]

  var body: some View {
    if rows.isEmpty {
      Text("Der Zeitraum umfasst keine Monate.").font(.caption).foregroundStyle(.secondary)
    } else {
      let peak = rows.lazy.flatMap { $0.months + [$0.total, $0.average] }
        .compactMap { $0 }.map { abs(Double($0)) }.max() ?? 0
      ScrollView(.horizontal) {
        Grid(alignment: .trailing, horizontalSpacing: 6, verticalSpacing: 5) {
          GridRow {
            Text("Jahr")
            ForEach(months, id: \.self) { Text($0) }
            Text("Σ").accessibilityLabel("Jahressumme")
            if showAverage { Text("⌀").accessibilityLabel("Monatsdurchschnitt") }
          }.font(.caption.weight(.semibold))
          ForEach(rows, id: \.year) { row in
            GridRow {
              Text(String(row.year)).font(.caption.weight(.medium))
              ForEach(months.indices, id: \.self) { month in
                cell(row.months[month], label: "\(months[month]) \(row.year)", scale: peak)
              }
              cell(row.total, label: "Jahressumme \(row.year)", scale: peak)
              if showAverage {
                cell(row.average, label: "Monatsdurchschnitt \(row.year)", scale: peak)
              }
            }
          }
        }
      }
    }
  }

  @ViewBuilder private func cell(_ value: Int64?, label: String, scale: Double) -> some View {
    if let value {
      let amount = (Decimal(value) / 100).formatted(
        .currency(code: currency).precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
      ChartHeatmapCell(
        title: label, value: amount,
        tint: WorkbenchChartStyle.heatmapTint(Double(value), scale: scale)
      )
      .frame(minWidth: 70)
    } else {
      Color.clear.frame(width: 70, height: 25).accessibilityHidden(true)
    }
  }
}
