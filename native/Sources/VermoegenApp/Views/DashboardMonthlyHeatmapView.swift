import SwiftUI

struct DashboardMonthlyHeatmapView: View {
  let matrix: DashboardMonthlyHeatmap
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    Text(matrix.seriesDescription)
      .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
    if matrix.rows.isEmpty || matrix.rows.allSatisfy({ $0.id == "geom" }) {
      Text("Keine Monate mit einem auswertbaren Bestand im gewählten Zeitraum.")
        .font(.caption).foregroundStyle(.secondary)
    } else {
      ScrollView(.horizontal) {
        Grid(alignment: .leading, horizontalSpacing: 5, verticalSpacing: 5) {
          GridRow {
            Text("Jahr").font(.caption2.weight(.semibold))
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
                .accessibilityLabel(row.id == "geom" ? "Geometrisches Mittel" : row.title)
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
    let rgb = value.map {
      matrix.schema.rgb($0, background: colorScheme == .dark ? 0x292929 : 0xffffff)
    }
    let background =
      rgb.map(dashboardColor)
      ?? (cell == .unavailable ? Color.secondary.opacity(0.07) : .clear)
    let foreground =
      rgb.map { code -> Color in
        DashboardYearlyHeatmapConfiguration.ColorSchema.usesDarkText(on: code) ? .black : .white
      } ?? .secondary
    let label = cell == .outsidePeriod ? "" : WorkbenchFormat.percent(value, signed: true)
    let rowTitle = row.id == "geom" ? "Geometrisches Mittel" : row.title
    return Text(label)
      .font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.70)
      .frame(width: 70, height: 25)
      .foregroundStyle(foreground)
      .background(background, in: RoundedRectangle(cornerRadius: 4))
      .accessibilityLabel("\(rowTitle), \(column.help)")
      .accessibilityValue(value == nil ? "Offen" : label)
      .accessibilityHidden(cell == .outsidePeriod)
  }
}
