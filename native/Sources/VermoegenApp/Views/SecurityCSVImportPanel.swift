import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PortfolioCore
import PortfolioIO

struct SecurityCSVImportSession {
  let document: PortfolioDocument
  let identity: UUID
  let revision: Int64
  func isCurrent(identity: UUID, revision: Int64, databaseReady: Bool) -> Bool {
    databaseReady && self.identity == identity && self.revision == revision
  }
}

/// File selection and preview are bound to the same database identity/revision.
struct SecurityCSVImportPanel: View {
  @ObservedObject var model: AppModel
  @State private var session: SecurityCSVImportSession?
  @State private var text = ""
  @State private var filename = ""
  @State private var columnNames = ["isin":"ISIN", "wkn":"WKN", "ticker":"Ticker-Symbol", "name":"Wertpapiername", "currency":"Währung", "note":"Notiz", "date":"Kursdatum", "quote":"Kurs"]
  @State private var decimalSeparator = ","
  @State private var mappingEdited = false
  @State private var preview: SecurityCSVPreview?
  @State private var message: String?
  private let baseFields = [("isin","ISIN"),("wkn","WKN"),("ticker","Ticker"),("name","Name"),("currency","Währung"),("note","Notiz"),("date","Kursdatum"),("quote","Kurs")]

  private var fields: [(String, String)] {
    baseFields + (model.document.securityAttributeDefinitions ?? [])
      .filter { $0.target == "name.abuchen.portfolio.model.Security" && ($0.kind == "date" || $0.kind == "limit") }
      .map { ("attribute:" + $0.id, $0.name) }
  }
  private func column(_ key: String) -> String {
    if let explicit = columnNames[key] { return explicit }
    return fields.first { $0.0 == key }?.1 ?? ""
  }
  private var current: Bool {
    session?.isCurrent(identity: model.documentIdentity, revision: model.documentRevision,
      databaseReady: model.databaseReady) == true
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(
        "Wertpapierstammdaten aus CSV",
        "Neue Wertpapiere und Änderungen an vorhandenen Stammdaten prüfen")
      HStack(spacing: 10) {
        Button(action: chooseFile) {
          Label("CSV auswählen …", systemImage: "folder")
        }.disabled(!model.databaseReady)
        Text(filename.isEmpty ? "Keine Datei ausgewählt" : filename)
          .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
      }
      DisclosureGroup("CSV-Spalten und Dezimaltrennzeichen") {
        VStack(alignment: .leading, spacing: 10) {
          Text("Ordne Feldern bei Bedarf abweichende Spaltenüberschriften zu.")
            .font(.caption).foregroundStyle(.secondary)
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 10)], spacing: 8) {
            ForEach(fields, id: \.0) { field in
              VStack(alignment: .leading, spacing: 3) {
                Text(field.1).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(
                  field.1, text: Binding(
                    get: { column(field.0) },
                    set: {
                      guard $0 != column(field.0) else { return }
                      columnNames[field.0] = $0
                      mappingEdited = true
                      preview = nil
                    })
                )
                .labelsHidden()
              }
            }
          }
          Picker("Dezimaltrennzeichen", selection: $decimalSeparator) {
            Text("Komma").tag(",")
            Text("Punkt").tag(".")
          }
          .frame(maxWidth: 250)
          .onChange(of: decimalSeparator) { _, _ in
            mappingEdited = true
            preview = nil
          }
        }.padding(.top, 6)
      }
      Button("Vorschau erstellen") {
        guard current, let session else { message = "Das Portfolio wurde geändert. Bitte die CSV erneut auswählen."; return }
        preview = parseSecurityCSV(text, document: session.document,
          mapping: SecurityCSVMapping(columns: columnNames, decimalSeparator: decimalSeparator.first))
        message = nil
      }.disabled(text.isEmpty || !current)
      if session != nil && !current {
        Text("Das Portfolio wurde geändert. Bitte die CSV erneut auswählen.").foregroundStyle(.orange)
      }
      if let preview {
        Text("\(preview.created.count) neue Wertpapiere · \(preview.updates.count) Änderungen").font(.subheadline)
        ForEach(preview.created, id: \.id) { security in
          VStack(alignment: .leading) {
            Text("Neu: \(security.name) · \(security.currency) · \(security.isin ?? security.ticker ?? "ohne Kennung")")
            if let note = security.note { Text("Notiz: \(note)").font(.caption) }
            ForEach(security.prices, id: \.date) { price in Text("Kurs \(price.date): \(price.value)").font(.caption) }
            ForEach((security.typedAttributes ?? [:]).keys.sorted(), id: \.self) { id in
              let value = security.typedAttributes![id]!
              Text("Attribut \(id): \(value.date ?? value.limit ?? "—") \(value.relationalOperator ?? "")").font(.caption)
            }
          }
        }
        ForEach(preview.updates, id: \.before.id) { update in
          VStack(alignment: .leading) {
            Text("Änderung: \(update.before.name)")
            if update.before.note != update.after.note {
              Text("Notiz: \(update.before.note ?? "—") → \(update.after.note ?? "—")").font(.caption)
            }
            ForEach((update.after.typedAttributes ?? [:]).keys.sorted(), id: \.self) { id in
              if update.before.typedAttributes?[id] != update.after.typedAttributes?[id], let value = update.after.typedAttributes?[id] {
                Text("Attribut \(id): \(value.date ?? value.limit ?? "—") \(value.relationalOperator ?? "")").font(.caption)
              }
            }
            ForEach(update.after.prices.filter { !update.before.prices.contains($0) }, id: \.date) { price in
              let old = update.before.prices.first { $0.date == price.date }?.value ?? "—"
              Text("Kurs \(price.date): \(old) → \(price.value)").font(.caption)
            }
          }
        }
        ForEach(Array(preview.warnings.enumerated()), id: \.offset) { _, warning in Text(warning).foregroundStyle(.secondary) }
        ForEach(Array(preview.errors.enumerated()), id: \.offset) { _, error in Text(error).foregroundStyle(.red) }
        Button("Alle Änderungen übernehmen") {
          guard current, let captured = session else { message = "Das Portfolio wurde geändert. Bitte erneut einlesen."; return }
          if model.commitSecurityCSV(preview, expectedRevision: captured.revision, expectedIdentity: captured.identity) {
            self.preview = nil; session = nil; text = ""; filename = ""; message = "Wertpapierdaten übernommen."
            mappingEdited = false
          } else { message = model.error }
        }.disabled(!current || !preview.errors.isEmpty || (preview.created.isEmpty && preview.updates.isEmpty))
      }
      if let message { Text(message).font(.caption) }
    }
    .trackPortfolioDraft(session != nil || mappingEdited, in: model)
  }
  private func chooseFile() {
    guard model.databaseReady else { return }
    let captured = SecurityCSVImportSession(document: model.document,
      identity: model.documentIdentity, revision: model.documentRevision)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      guard captured.isCurrent(identity: model.documentIdentity, revision: model.documentRevision,
        databaseReady: model.databaseReady) else {
        throw PortfolioIOError.invalid("Das Portfolio wurde während der Dateiauswahl geändert. Bitte erneut auswählen.")
      }
      let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard bytes <= 10 * 1024 * 1024 else {
        throw PortfolioIOError.invalid("Die CSV überschreitet die unterstützte Größe von 10 MB.")
      }
      let data = try Data(contentsOf: url)
      guard data.count <= 10 * 1024 * 1024, let content = String(data: data, encoding: .utf8) else {
        throw PortfolioIOError.invalid("Bitte eine UTF-8-CSV mit höchstens 10 MB verwenden.")
      }
      guard captured.isCurrent(identity: model.documentIdentity, revision: model.documentRevision,
        databaseReady: model.databaseReady) else {
        throw PortfolioIOError.invalid("Das Portfolio wurde geändert. Bitte erneut auswählen.")
      }
      let validKeys = Set(baseFields.map(\.0) + (captured.document.securityAttributeDefinitions ?? [])
        .filter { $0.target == "name.abuchen.portfolio.model.Security" }
        .map { "attribute:" + $0.id })
      columnNames = columnNames.filter { validKeys.contains($0.key) }
      text = content; filename = url.lastPathComponent; session = captured
      preview = nil; message = nil
    } catch {
      text = ""; filename = ""; preview = nil; session = nil; message = error.localizedDescription
    }
  }
}
