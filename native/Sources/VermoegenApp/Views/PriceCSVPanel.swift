import AppKit
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

struct PriceCSVControls: View {
  let security: Security
  @ObservedObject var model: AppModel
  @State private var importing = false

  var body: some View {
    Menu {
      Button("Historische Kurse aus CSV importieren …") { importing = true }
      Button("Historische Kurse als CSV exportieren …", action: export).disabled(
        security.prices.isEmpty)
    } label: {
      Label("Kursdatei", systemImage: "doc.text")
    }.fixedSize()
      .sheet(isPresented: $importing) {
        FinancialPreview { PriceCSVSheet(securityId: security.id, model: model) }
      }
  }

  private func export() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Kurse.csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let quotes = security.prices
      try exportPriceCSV(quotes).write(to: url, atomically: true, encoding: .utf8)
      model.status = "\(quotes.count) Kurse exportiert"
    } catch { model.error = error.localizedDescription }
  }
}

private struct PriceCSVSheet: View {
  let securityId: String
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var url: URL?
  @State private var dateColumn = "Datum"
  @State private var closeColumn = "Kurs"
  @State private var delimiter = ""
  @State private var decimalSeparator = ""
  @State private var replace = false
  @State private var loading = false
  @State private var document: DocumentStamp?
  @State private var preview: PriceCSVPreview?
  @State private var error: String?

  private struct MappingKey: Equatable {
    let dateColumn: String
    let closeColumn: String
    let delimiter: String
    let decimalSeparator: String
  }

  private struct ImportRow: Identifiable {
    enum Status { case new, changed, identical }
    var id: String { price.date }
    let price: Price
    let previous: Price?
    var status: Status {
      guard let previous else { return .new }
      return WorkbenchFormat.decimal(previous.value) == WorkbenchFormat.decimal(price.value)
        ? .identical : .changed
    }
  }

  private var security: Security? { model.document.securities.first { $0.id == securityId } }
  private var mappingKey: MappingKey {
    MappingKey(
      dateColumn: dateColumn, closeColumn: closeColumn, delimiter: delimiter,
      decimalSeparator: decimalSeparator)
  }
  private var rows: [ImportRow] {
    guard let security, let preview else { return [] }
    let existing = Dictionary(
      security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, newest in newest })
    return preview.prices.map { ImportRow(price: $0, previous: existing[$0.date]) }
  }

  var body: some View {
    let rows = rows
    let count = rows.filter { $0.status == .new || (replace && $0.status == .changed) }.count
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle("Historische Kurse aus CSV importieren", security?.name)
      HStack {
        Button("Datei auswählen …", action: chooseFile).disabled(loading)
        if let url { Text(url.lastPathComponent).lineLimit(1).help(url.lastPathComponent) }
        Spacer()
        Button("Vorschau erstellen", action: prepare).disabled(url == nil || loading)
        if loading { ProgressView().controlSize(.small) }
      }
      DisclosureGroup("CSV-Spalten und Trennzeichen") {
        VStack {
          HStack {
            TextField("Datumsspalte", text: $dateColumn)
            TextField("Kursspalte", text: $closeColumn)
          }
          HStack {
            Picker("Spaltentrenner", selection: $delimiter) {
              Text("Automatisch").tag("")
              Text("Semikolon").tag(";")
              Text("Komma").tag(",")
              Text("Tabulator").tag("\t")
            }
            Picker("Dezimaltrennzeichen", selection: $decimalSeparator) {
              Text("Automatisch").tag("")
              Text("Komma").tag(",")
              Text("Punkt").tag(".")
            }
          }
        }.padding(.top, 7).disabled(loading)
      }
      if let error {
        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).font(.subheadline)
      }
      if let preview {
        DataWarnings(title: "Importfehler", messages: preview.errors)
        DataWarnings(title: "Importhinweise", messages: preview.warnings)
        if !rows.isEmpty { priceTable(rows) }
        if rows.contains(where: { $0.status == .changed }) {
          Toggle("Vorhandene Kurse mit abweichendem Wert ersetzen", isOn: $replace)
        }
        if document != DocumentStamp(model) {
          Text("Das Portfolio wurde seit der Vorschau geändert. Erstelle eine neue Vorschau.").font(
            .caption
          ).foregroundStyle(.secondary)
        }
      }
      HStack {
        if preview != nil {
          Text("\(count) Kurse zur Übernahme").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Kurse übernehmen", action: commit).buttonStyle(.borderedProminent).keyboardShortcut(
          .defaultAction
        )
        .disabled(
          count == 0 || loading || preview?.errors.isEmpty != true
            || document != DocumentStamp(model))
      }
    }.padding(16).frame(width: 625)
      .onChange(of: mappingKey) { _, _ in clearPreview() }
  }

  private func priceTable(_ rows: [ImportRow]) -> some View {
    let currency = security?.currency ?? model.document.baseCurrency
    return Table(rows) {
      TableColumn("Datum") { row in Text(WorkbenchFormat.dayLabel(row.price.date)).monospacedDigit()
      }.width(min: 82)
      TableColumn("CSV-Kurs") { row in
        Text(WorkbenchFormat.number(row.price.value)).monospacedDigit()
      }.width(min: 87)
      TableColumn("Vorhandener Kurs") { row in
        Text(WorkbenchFormat.number(row.previous?.value)).monospacedDigit()
      }.width(min: 106)
      TableColumn("Übernahme") { row in
        switch row.status {
        case .new: Text("Neu").foregroundStyle(WorkbenchStyle.teal)
        case .changed: Text(replace ? "Ersetzen" : "Überspringen").foregroundStyle(.secondary)
        case .identical: Text("Identisch").foregroundStyle(.secondary)
        }
      }.width(min: 95)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .accessibilityLabel("Kursvorschau in \(currency)")
      .frame(height: tableHeight(rows.count, maxHeight: 280))
  }

  private func chooseFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK else { return }
    url = panel.url
    clearPreview()
  }

  private func clearPreview() {
    preview = nil
    document = nil
    replace = false
    error = nil
  }

  private func prepare() {
    guard let url, !loading else { return }
    clearPreview()
    let mapping = PriceCSVMapping(
      dateColumn: optional(dateColumn) ?? "Datum",
      closeColumn: optional(closeColumn) ?? "Kurs",
      delimiter: delimiter.first,
      decimalSeparator: decimalSeparator.first
    )
    let expected = DocumentStamp(model)
    loading = true
    Task {
      do {
        let result = try await Task.detached {
          guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= 64 * 1024 * 1024
          else {
            throw ViewInputError("Die Datei ist zu groß.")
          }
          return parsePriceCSV(try String(contentsOf: url, encoding: .utf8), mapping: mapping)
        }.value
        if DocumentStamp(model) == expected {
          preview = result
          document = expected
        } else {
          error = "Das Portfolio wurde während des Einlesens geändert. Erstelle eine neue Vorschau."
        }
      } catch let failure { error = failure.localizedDescription }
      loading = false
    }
  }

  private func commit() {
    guard let preview, preview.errors.isEmpty, document == DocumentStamp(model)
    else { return }
    let candidates = rows.filter { $0.status == .new || (replace && $0.status == .changed) }.map(
      \.price)
    guard !candidates.isEmpty else { return }
    if model.updateDocument(
      "\(candidates.count) Kurse importiert",
      { document in
        guard let index = document.securities.firstIndex(where: { $0.id == securityId }) else {
          throw ViewInputError("Das Wertpapier fehlt.")
        }
        applyPriceCSV(candidates, to: &document.securities[index])
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
