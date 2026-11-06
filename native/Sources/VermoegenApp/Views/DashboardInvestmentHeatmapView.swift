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
                cell(row.months[month], label: "\(months[month]) \(row.year)")
              }
              cell(row.total, label: "Jahressumme \(row.year)")
              if showAverage { cell(row.average, label: "Monatsdurchschnitt \(row.year)") }
            }
          }
        }
      }
    }
  }

  private func cell(_ value: Int64?, label: String) -> some View {
    let amount = value.map {
      (Decimal($0) / 100).formatted(
        .currency(code: currency).precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
    } ?? ""
    return Text(amount)
      .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
      .frame(minWidth: 62, minHeight: 23, alignment: .trailing)
      .padding(.horizontal, 4)
      .background(
        value.map { ($0 < 0 ? Color.red : WorkbenchStyle.teal).opacity($0 == 0 ? 0.04 : 0.14) }
          ?? .clear, in: RoundedRectangle(cornerRadius: 4))
      .help(amount)
      .accessibilityLabel(label)
      .accessibilityValue(amount)
      .accessibilityHidden(value == nil)
  }
}
