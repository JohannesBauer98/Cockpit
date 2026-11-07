import AppContracts
import AppInterface
import DesignSystem
import SwiftUI

package struct DashboardMonthlyHeatmapView: View {
  @State private var order: [TableColumnSort<DashboardMonthlyHeatmap.Row>] = []
  package let matrix: DashboardMonthlyHeatmap

  package var body: some View {
    let catalog = TableSortCatalog<DashboardMonthlyHeatmap.Row>()
    let yearSort = catalog.text("year", { $0.id })
    let valueSorts = matrix.columns.enumerated().map { index, column in
      catalog.number(
        column.id, { row in row.cells.indices.contains(index) ? row.cells[index].number : nil })
    }
    let sorted = sortedTableRows(
      matrix.rows, using: catalog.resolve(order),
      pinned: { $0.id == "geom" })
    Text(matrix.seriesDescription)
      .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
    if matrix.rows.isEmpty || matrix.rows.allSatisfy({ $0.id == "geom" }) {
      Text(L10n.text("No months with a position that can be valued in the selected period."))
        .font(.caption).foregroundStyle(.secondary)
    } else {
      ScrollView(.horizontal) {
        Grid(alignment: .leading, horizontalSpacing: 5, verticalSpacing: 5) {
          GridRow {
            TableSortHeader(title: L10n.text("Year"), comparator: yearSort, order: $order)
              .font(.caption2.weight(.semibold))
            ForEach(Array(matrix.columns.enumerated()), id: \.offset) { index, column in
              TableSortHeader(title: column.title, comparator: valueSorts[index], order: $order)
                .font(.caption2.weight(.semibold))
                .frame(width: 70)
                .help(column.help)
                .accessibilityLabel(column.help)
            }
          }
          ForEach(sorted) { row in
            GridRow {
              Text(row.title).font(.caption2.weight(.medium))
                .frame(minWidth: 50, alignment: .leading)
                .accessibilityLabel(
                  row.id == "geom" ? L10n.text("Geometric Mean") : row.title)
              ForEach(Array(row.cells.enumerated()), id: \.offset) { index, cell in
                cellView(cell, row: row, column: matrix.columns[index])
              }
            }
          }
        }
      }
    }
  }

  private func cellView(
    _ cell: DashboardMonthlyHeatmap.Cell, row: DashboardMonthlyHeatmap.Row,
    column: DashboardMonthlyHeatmap.Column
  ) -> some View {
    let value = cell.number
    let label = cell == .outsidePeriod ? "" : WorkbenchFormat.percent(value, signed: true)
    let rowTitle = row.id == "geom" ? L10n.text("Geometric Mean") : row.title
    return Group {
      if cell == .outsidePeriod {
        Color.clear.accessibilityHidden(true)
      } else {
        ChartHeatmapCell(
          title: "\(rowTitle) · \(column.help)",
          value: value == nil ? "—" : label, tint: WorkbenchChartStyle.heatmapTint(value),
          foreground: value == nil ? .secondary : .primary,
          detail: value == nil ? L10n.text("No Value Available") : nil)
      }
    }
    .frame(width: 70, height: 25)
  }

  package init(matrix: DashboardMonthlyHeatmap) {
    self.matrix = matrix
  }
}
