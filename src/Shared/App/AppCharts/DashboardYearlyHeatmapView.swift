import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

package struct DashboardYearlyHeatmapView: View {
  @State private var order: [TableColumnSort<DashboardYearlyHeatmap.Row>] = []
  package let matrix: DashboardYearlyHeatmap

  package var body: some View {
    let catalog = TableSortCatalog<DashboardYearlyHeatmap.Row>()
    let yearSort = catalog.text("year", { $0.id })
    let valueSorts = matrix.columns.enumerated().map { index, column in
      catalog.number(
        column.id, { row in row.values.indices.contains(index) ? row.values[index] : nil })
    }
    let sorted = sortedTableRows(
      matrix.rows, using: catalog.resolve(order),
      pinned: { Int($0.id) == nil })
    if matrix.rows.isEmpty || matrix.columns.isEmpty {
      Text(L10n.text("No calendar years or data series in the selected period."))
        .font(.caption).foregroundStyle(.secondary)
    } else {
      Text(L10n.text("Full calendar years · Values in percent"))
        .font(.caption2).foregroundStyle(.secondary)
      ScrollView(.horizontal) {
        Grid(alignment: .leading, horizontalSpacing: 5, verticalSpacing: 5) {
          GridRow {
            TableSortHeader(title: L10n.text("Year"), comparator: yearSort, order: $order)
              .font(.caption2.weight(.semibold))
            ForEach(Array(matrix.columns.enumerated()), id: \.offset) { index, column in
              TableSortHeader(title: column.title, comparator: valueSorts[index], order: $order)
                .font(.caption2.weight(.semibold)).lineLimit(2)
                .frame(width: 102, alignment: .leading).help(column.title)
            }
          }
          ForEach(sorted) { row in
            GridRow {
              Text(row.title).font(.caption2.weight(.medium))
                .lineLimit(2).frame(minWidth: 47, maxWidth: 90, alignment: .leading)
              ForEach(Array(row.values.enumerated()), id: \.offset) { index, value in
                cell(value, row: row.title, column: matrix.columns[index].title)
              }
            }
          }
        }
      }
    }
  }

  private func cell(_ value: Double?, row: String, column: String) -> some View {
    let label = WorkbenchFormat.percent(value, signed: true)
    return ChartHeatmapCell(
      title: "\(row) · \(column)", value: label, tint: WorkbenchChartStyle.heatmapTint(value),
      foreground: value == nil ? .secondary : .primary,
      detail: value == nil ? L10n.text("No Value Available") : nil
    )
    .frame(width: 102, height: 25)
  }

  package init(matrix: DashboardYearlyHeatmap) {
    self.matrix = matrix
  }
}
