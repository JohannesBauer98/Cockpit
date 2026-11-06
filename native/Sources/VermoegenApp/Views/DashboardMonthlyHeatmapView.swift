import SwiftUI

struct DashboardMonthlyHeatmapView: View {
  let matrix: DashboardMonthlyHeatmap

  var body: some View {
    Text(matrix.seriesDescription)
      .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
    if matrix.rows.isEmpty || matrix.rows.allSatisfy({ $0.id == "geom" }) {
      Text(L10n.text("Keine Monate mit einem auswertbaren Bestand im gewählten Zeitraum."))
        .font(.caption).foregroundStyle(.secondary)
    } else {
      ScrollView(.horizontal) {
        Grid(alignment: .leading, horizontalSpacing: 5, verticalSpacing: 5) {
          GridRow {
            Text(L10n.text("Jahr")).font(.caption2.weight(.semibold))
            ForEach(matrix.columns) { column in
              Text(column.title)
                .font(.caption2.weight(.semibold))
                .frame(width: 70)
                .help(column.help)
                .accessibilityLabel(column.help)
            }
          }
          ForEach(matrix.rows) { row in
            GridRow {
              Text(row.title).font(.caption2.weight(.medium))
                .frame(minWidth: 50, alignment: .leading)
                .accessibilityLabel(
                  row.id == "geom" ? L10n.text("Geometrisches Mittel") : row.title)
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
    let rowTitle = row.id == "geom" ? L10n.text("Geometrisches Mittel") : row.title
    return Group {
      if cell == .outsidePeriod {
        Color.clear.accessibilityHidden(true)
      } else {
        ChartHeatmapCell(
          title: "\(rowTitle) · \(column.help)",
          value: value == nil ? "—" : label, tint: WorkbenchChartStyle.heatmapTint(value),
          foreground: value == nil ? .secondary : .primary,
          detail: value == nil ? L10n.text("Kein bewertbarer Wert") : nil)
      }
    }
    .frame(width: 70, height: 25)
  }
}
