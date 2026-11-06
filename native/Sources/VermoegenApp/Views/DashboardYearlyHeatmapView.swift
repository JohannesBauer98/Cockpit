import PortfolioCore
import SwiftUI

struct DashboardYearlyHeatmapView: View {
  let matrix: DashboardYearlyHeatmap

  var body: some View {
    if matrix.rows.isEmpty || matrix.columns.isEmpty {
      Text(L10n.text("Keine Kalenderjahre oder Datenreihen im gewählten Zeitraum."))
        .font(.caption).foregroundStyle(.secondary)
    } else {
      Text(L10n.text("Vollständige Kalenderjahre · Werte in Prozent"))
        .font(.caption2).foregroundStyle(.secondary)
      ScrollView(.horizontal) {
        Grid(alignment: .leading, horizontalSpacing: 5, verticalSpacing: 5) {
          GridRow {
            Text(L10n.text("Jahr")).font(.caption2.weight(.semibold))
            ForEach(Array(matrix.columns.enumerated()), id: \.offset) { _, column in
              Text(column.title)
                .font(.caption2.weight(.semibold)).lineLimit(2)
                .frame(width: 102, alignment: .leading).help(column.title)
            }
          }
          ForEach(matrix.rows) { row in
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
      detail: value == nil ? L10n.text("Kein bewertbarer Wert") : nil
    )
    .frame(width: 102, height: 25)
  }
}

struct DashboardYearlyHeatmapOptions: View {
  @Binding var widget: DashboardWidget
  let document: PortfolioDocument
  @Environment(\.assetVisibility) private var visibility
  @State private var adding = ""
  private typealias Config = DashboardYearlyHeatmapConfiguration

  var body: some View {
    let rows = Config.series(widget.configuration[Config.seriesKey])
    let choices = Config.options(document)
    let names = Dictionary(uniqueKeysWithValues: choices.map { ($0.id, $0.title) })
    let editable = Config.editable(rows, in: document)
    DisclosureGroup(L10n.text("Jahresdatenreihen")) {
      Text(
        L10n.text(
          "Die Reihen stehen nebeneinander. Jede Zeile zeigt ein vollständiges Kalenderjahr.")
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
            .accessibilityLabel(L10n.text("Reihe %@ entfernen", title))
          }
        }.buttonStyle(.borderless)
      }
      if editable {
        let chosen = Set(rows.map(\.id))
        let available = visibleDashboardHeatmapOptions(document, visibility: visibility)
          .filter { !chosen.contains($0.id) }
        Picker(L10n.text("Reihe hinzufügen"), selection: $adding) {
          Text(L10n.text("Bitte wählen")).tag("")
          if !adding.isEmpty && !available.contains(where: { $0.id == adding }) {
            Text(L10n.text("Auswahl nicht verfügbar")).tag(adding)
          }
          ForEach(available) { Text($0.title).tag($0.id) }
        }
        Button(L10n.text("Reihe hinzufügen")) {
          Config.add(adding, to: &widget, document: document)
          adding = ""
        }
        .disabled(rows.count >= 24 || !available.contains(where: { $0.id == adding }))
        Button(L10n.text("Standardreihe wiederherstellen")) {
          widget.configuration[Config.seriesKey] = nil
        }
        .disabled(widget.configuration[Config.seriesKey] == nil)
      } else {
        Text(L10n.text("Die importierte Auswahl enthält geschützte Reihen und bleibt erhalten."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    ornamentOptions
    schemaPicker
  }

  private var ornamentOptions: some View {
    let layout = Config.ornaments(widget.configuration[Config.layoutKey])
    return DisclosureGroup(L10n.text("Jahreszusätze")) {
      ForEach(Config.Ornament.allCases, id: \.self) { ornament in
        Toggle(
          ornament.title,
          isOn: Binding(
            get: { layout.values.contains(ornament) },
            set: { Config.set(ornament, enabled: $0, in: &widget) }))
      }.disabled(!layout.valid)
      if !layout.valid {
        Text(L10n.text("Ein unbekannter importierter Zusatz bleibt erhalten."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var schemaPicker: some View {
    let raw = widget.configuration[Config.schemaKey] ?? ""
    let unknown = !raw.isEmpty && Config.ColorSchema(rawValue: raw) == nil
    return Picker(
      L10n.text("Farbschema für Portfolio Performance"),
      selection: Binding(
        get: { widget.configuration[Config.schemaKey] ?? "" },
        set: { widget.configuration[Config.schemaKey] = $0.isEmpty ? nil : $0 }
      )
    ) {
      Text(L10n.text("Standard")).tag("")
      if unknown { Text(L10n.text("Importiertes Farbschema")).tag(raw) }
      ForEach(Config.ColorSchema.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
    }.disabled(unknown)
      .help(
        L10n.text(
          "Diese Einstellung wird beim PP-XML-Austausch verwendet. Vermögen zeigt Grüntöne."))
  }

  private func move(_ index: Int, offset: Int, count: Int) -> some View {
    let title =
      offset < 0
      ? L10n.text("Reihe nach links verschieben") : L10n.text("Reihe nach rechts verschieben")
    return Button {
      Config.move(index, offset: offset, in: &widget, document: document)
    } label: {
      Image(systemName: offset < 0 ? "arrow.left" : "arrow.right")
    }
    .disabled(!(0..<count).contains(index + offset))
    .help(title).accessibilityLabel(title)
  }
}
