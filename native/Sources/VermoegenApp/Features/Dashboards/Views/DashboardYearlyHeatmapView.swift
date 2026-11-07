import AppContracts
import AppInterface
import DesignSystem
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

package struct DashboardYearlyHeatmapOptions: View {
  @Binding package var widget: DashboardWidget
  package let document: PortfolioDocument
  @Environment(\.assetVisibility) private var visibility
  @State private var adding = ""
  private typealias Config = DashboardYearlyHeatmapConfiguration

  package var body: some View {
    let rows = Config.series(widget.configuration[Config.seriesKey])
    let choices = Config.options(document)
    let names = Dictionary(uniqueKeysWithValues: choices.map { ($0.id, $0.title) })
    let editable = Config.editable(rows, in: document)
    DisclosureGroup(L10n.text("Annual Data Series")) {
      Text(
        L10n.text(
          "The series appear side by side. Each row shows a full calendar year.")
      )
      .font(.caption).foregroundStyle(.secondary)
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        let title = names[row.id] ?? row.id
        HStack {
          Text(title).lineLimit(2)
          Spacer(minLength: 0)
          if editable {
            move(index, offset: -1, count: rows.count)
            move(index, offset: 1, count: rows.count)
            Button {
              Config.remove(index, from: &widget, document: document)
            } label: {
              Image(systemName: "minus.circle")
            }
            .disabled(rows.count <= 1)
            .accessibilityLabel(L10n.text("Remove Series %@", title))
          }
        }.buttonStyle(.borderless)
      }
      if editable {
        let chosen = Set(rows.map(\.id))
        let available = visibleDashboardHeatmapOptions(document, visibility: visibility)
          .filter { !chosen.contains($0.id) }
        Picker(L10n.text("Add Series"), selection: $adding) {
          Text(L10n.text("Please select")).tag("")
          if !adding.isEmpty && !available.contains(where: { $0.id == adding }) {
            Text(L10n.text("Selection Unavailable")).tag(adding)
          }
          ForEach(available) { Text($0.title).tag($0.id) }
        }
        Button(L10n.text("Add Series")) {
          Config.add(adding, to: &widget, document: document)
          adding = ""
        }
        .disabled(rows.count >= 24 || !available.contains(where: { $0.id == adding }))
        Button(L10n.text("Restore Default Series", key: "dashboard.restoreDefaultSeries")) {
          widget.configuration[Config.seriesKey] = nil
        }
        .disabled(widget.configuration[Config.seriesKey] == nil)
      } else {
        Text(L10n.text("The imported selection contains protected series and is preserved."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    ornamentOptions
    schemaPicker
  }

  private var ornamentOptions: some View {
    let layout = Config.ornaments(widget.configuration[Config.layoutKey])
    return DisclosureGroup(L10n.text("Annual Summary Options")) {
      ForEach(Config.Ornament.allCases, id: \.self) { ornament in
        Toggle(
          ornament.title,
          isOn: Binding(
            get: { layout.values.contains(ornament) },
            set: { Config.set(ornament, enabled: $0, in: &widget) }))
      }.disabled(!layout.valid)
      if !layout.valid {
        Text(L10n.text("An unknown imported summary option is preserved."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var schemaPicker: some View {
    let raw = widget.configuration[Config.schemaKey] ?? ""
    let unknown = !raw.isEmpty && Config.ColorSchema(rawValue: raw) == nil
    return Picker(
      L10n.text("Colour Scheme for Portfolio Performance"),
      selection: Binding(
        get: { widget.configuration[Config.schemaKey] ?? "" },
        set: { widget.configuration[Config.schemaKey] = $0.isEmpty ? nil : $0 }
      )
    ) {
      Text(L10n.text("Default")).tag("")
      if unknown { Text(L10n.text("Imported Colour Scheme")).tag(raw) }
      ForEach(Config.ColorSchema.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
    }.disabled(unknown)
      .help(
        L10n.text(
          "This setting is used for PP XML exchange. Vermögen displays shades of green."))
  }

  private func move(_ index: Int, offset: Int, count: Int) -> some View {
    let title =
      offset < 0
      ? L10n.text("Move Series Left") : L10n.text("Move Series Right")
    return Button {
      Config.move(index, offset: offset, in: &widget, document: document)
    } label: {
      Image(systemName: offset < 0 ? "arrow.left" : "arrow.right")
    }
    .disabled(!(0..<count).contains(index + offset))
    .help(title).accessibilityLabel(title)
  }

  package init(widget: Binding<DashboardWidget>, document: PortfolioDocument) {
    self._widget = widget
    self.document = document
  }
}
