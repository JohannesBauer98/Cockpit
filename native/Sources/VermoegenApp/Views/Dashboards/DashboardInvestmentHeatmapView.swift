import PortfolioCore
import SwiftUI

struct DashboardInvestmentHeatmapView: View {
  let rows: [InvestmentHeatmapYear]
  let currency: String
  let showAverage: Bool

  private let months = [
    "Jan", "Feb", L10n.text("Mar"), "Apr", L10n.text("May"), "Jun", "Jul", "Aug", "Sep",
    L10n.text("Oct"), "Nov", L10n.text("Dec"),
  ]

  var body: some View {
    if rows.isEmpty {
      Text(L10n.text("The period does not cover any months.")).font(.caption).foregroundStyle(
        .secondary)
    } else {
      let peak = rows.lazy.flatMap { $0.months + [$0.total, $0.average] }
        .compactMap { $0 }.map { abs(Double($0)) }.max() ?? 0
      ScrollView(.horizontal) {
        Grid(alignment: .trailing, horizontalSpacing: 6, verticalSpacing: 5) {
          GridRow {
            Text(L10n.text("Year"))
            ForEach(months, id: \.self) { Text($0) }
            Text("Σ").accessibilityLabel(L10n.text("Annual Total"))
            if showAverage { Text("⌀").accessibilityLabel(L10n.text("Monthly Average")) }
          }.font(.caption.weight(.semibold))
          ForEach(rows, id: \.year) { row in
            GridRow {
              Text(String(row.year)).font(.caption.weight(.medium))
              ForEach(months.indices, id: \.self) { month in
                cell(row.months[month], label: "\(months[month]) \(row.year)", scale: peak)
              }
              cell(row.total, label: L10n.text("Annual Total for %@", String(row.year)), scale: peak)
              if showAverage {
                cell(
                  row.average, label: L10n.text("Monthly Average for %@", String(row.year)),
                  scale: peak)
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
