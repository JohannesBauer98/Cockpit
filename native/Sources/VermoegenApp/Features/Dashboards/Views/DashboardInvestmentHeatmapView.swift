import AppContracts
import AppInterface
import DesignSystem
import PortfolioCore
import SwiftUI

package struct DashboardInvestmentHeatmapView: View {
  @State private var order: [TableColumnSort<InvestmentHeatmapYear>] = []
  @State private var privateOrder: [TableColumnSort<InvestmentHeatmapYear>] = []
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let rows: [InvestmentHeatmapYear]
  package let currency: String
  package let showAverage: Bool

  private let months = [
    "Jan", "Feb", L10n.text("Mar"), "Apr", L10n.text("May"), "Jun", "Jul", "Aug", "Sep",
    L10n.text("Oct"), "Nov", L10n.text("Dec"),
  ]

  package var body: some View {
    let sorting = hidesFinancialValues ? $privateOrder : $order
    let catalog = TableSortCatalog<InvestmentHeatmapYear>()
    let yearSort = catalog.number("year", { Double($0.year) })
    let monthSorts = months.indices.map { month in
      catalog.decimal("month-\(month)", { $0.months[month].map(String.init) })
    }
    let totalSort = catalog.decimal("total", { String($0.total) })
    let averageSort = catalog.decimal("average", { $0.average.map(String.init) })
    let sorted = sortedTableRows(
      rows, using: catalog.resolve(sorting.wrappedValue),
      hidingFinancialValues: hidesFinancialValues)
    if rows.isEmpty {
      Text(L10n.text("The period does not cover any months.")).font(.caption).foregroundStyle(
        .secondary)
    } else {
      let peak =
        rows.lazy.flatMap { $0.months + [$0.total, $0.average] }
        .compactMap { $0 }.map { abs(Double($0)) }.max() ?? 0
      ScrollView(.horizontal) {
        Grid(alignment: .trailing, horizontalSpacing: 6, verticalSpacing: 5) {
          GridRow {
            TableSortHeader(title: L10n.text("Year"), comparator: yearSort, order: sorting)
            ForEach(months.indices, id: \.self) { month in
              TableSortHeader(title: months[month], comparator: monthSorts[month], order: sorting)
            }
            TableSortHeader(title: "Σ", comparator: totalSort, order: sorting)
              .accessibilityLabel(L10n.text("Annual Total"))
            if showAverage {
              TableSortHeader(title: "⌀", comparator: averageSort, order: sorting)
                .accessibilityLabel(L10n.text("Monthly Average"))
            }
          }.font(.caption.weight(.semibold))
          ForEach(sorted, id: \.year) { row in
            GridRow {
              Text(String(row.year)).font(.caption.weight(.medium))
              ForEach(months.indices, id: \.self) { month in
                cell(row.months[month], label: "\(months[month]) \(row.year)", scale: peak)
              }
              cell(
                row.total, label: L10n.text("Annual Total for %@", String(row.year)), scale: peak)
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

  package init(rows: [InvestmentHeatmapYear], currency: String, showAverage: Bool) {
    self.rows = rows
    self.currency = currency
    self.showAverage = showAverage
  }
}
