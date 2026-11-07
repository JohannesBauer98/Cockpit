import AppContracts
import AppInterface
import AppKit
import DesignSystem
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

package struct SecurityCSVImportSession {
  package let document: PortfolioDocument
  package let identity: UUID
  package let revision: Int64
  package func isCurrent(identity: UUID, revision: Int64, databaseReady: Bool) -> Bool {
    databaseReady && self.identity == identity && self.revision == revision
  }

  package init(document: PortfolioDocument, identity: UUID, revision: Int64) {
    self.document = document
    self.identity = identity
    self.revision = revision
  }
}

/// File selection and preview are bound to the same database identity/revision.
package struct SecurityCSVImportPanel: View {
  @ObservedObject package var model: FeatureModel
  @State private var session: SecurityCSVImportSession?
  @State private var text = ""
  @State private var filename = ""
  @State private var columnNames = [
    "isin": "ISIN", "wkn": "WKN", "ticker": "Ticker-Symbol", "name": "Wertpapiername",
    "currency": "Währung", "note": "Notiz", "date": "Kursdatum", "quote": "Kurs",
  ]
  @State private var decimalSeparator = ","
  @State private var mappingEdited = false
  @State private var preview: SecurityCSVPreview?
  @State private var message: String?
  private let baseFields = [
    ("isin", "ISIN"), ("wkn", "WKN"), ("ticker", "Ticker"), ("name", "Name"),
    ("currency", "Währung"), ("note", "Notiz"), ("date", "Kursdatum"), ("quote", "Kurs"),
  ]

  private var fields: [(String, String)] {
    baseFields
      + (model.document.securityAttributeDefinitions ?? [])
      .filter {
        $0.target == "name.abuchen.portfolio.model.Security"
          && ($0.kind == "date" || $0.kind == "limit")
      }
      .map { ("attribute:" + $0.id, $0.name) }
  }
  private func column(_ key: String) -> String {
    if let explicit = columnNames[key] { return explicit }
    return fields.first { $0.0 == key }?.1 ?? ""
  }
  private var current: Bool {
    session?.isCurrent(
      identity: model.documentIdentity, revision: model.documentRevision,
      databaseReady: model.databaseReady) == true
  }
  package var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(
        L10n.text("Security data from CSV"),
        L10n.text("Review new securities and changes to existing security data"))
      HStack(spacing: 10) {
        Button(action: chooseFile) {
          Label(L10n.text("Choose CSV …"), systemImage: "folder")
        }.disabled(!model.databaseReady)
        Text(filename.isEmpty ? L10n.text("No file selected") : filename)
          .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
      }
      DisclosureGroup(L10n.text("CSV columns and decimal separator")) {
        VStack(alignment: .leading, spacing: 10) {
          Text(L10n.text("Map fields to different column headers as needed."))
            .font(.caption).foregroundStyle(.secondary)
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 10)], spacing: 8) {
            ForEach(fields, id: \.0) { field in
              let label = field.0.hasPrefix("attribute:") ? field.1 : L10n.legacyText(field.1)
              VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(
                  label,
                  text: Binding(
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
          Picker(L10n.text("Decimal separator"), selection: $decimalSeparator) {
            Text(L10n.text("Comma")).tag(",")
            Text(L10n.text("Dot")).tag(".")
          }
          .frame(maxWidth: 250)
          .onChange(of: decimalSeparator) { _, _ in
            mappingEdited = true
            preview = nil
          }
        }.padding(.top, 6)
      }
      Button(L10n.text("Create preview")) {
        guard current, let session else {
          message = L10n.text("The portfolio has changed. Choose the CSV file again.")
          return
        }
        preview = parseSecurityCSV(
          text, document: session.document,
          mapping: SecurityCSVMapping(
            columns: columnNames, decimalSeparator: decimalSeparator.first))
        message = nil
      }.disabled(text.isEmpty || !current)
      if session != nil && !current {
        Text(L10n.text("The portfolio has changed. Choose the CSV file again.")).foregroundStyle(
          .orange)
      }
      if let preview {
        Text(
          L10n.text(
            "%@ new securities · %@ changes", String(preview.created.count),
            String(preview.updates.count))
        ).font(.subheadline)
        ForEach(preview.created, id: \.id) { security in
          VStack(alignment: .leading) {
            Text(
              L10n.text(
                "New: %@ · %@ · %@", security.name, security.currency,
                security.isin ?? security.ticker ?? L10n.text("no identifier")))
            if let note = security.note { Text(L10n.text("Note: %@", note)).font(.caption) }
            ForEach(security.prices, id: \.date) { price in
              Text(L10n.text("Quote %@: %@", price.date, price.value)).font(.caption)
            }
            ForEach((security.typedAttributes ?? [:]).keys.sorted(), id: \.self) { id in
              let value = security.typedAttributes![id]!
              Text(
                L10n.text(
                  "Attribute %@: %@ %@", id, value.date ?? value.limit ?? "—",
                  value.relationalOperator ?? "")
              ).font(.caption)
            }
          }
        }
        ForEach(preview.updates, id: \.before.id) { update in
          VStack(alignment: .leading) {
            Text(L10n.text("Change: %@", update.before.name))
            if update.before.note != update.after.note {
              Text(L10n.text("Note: %@ → %@", update.before.note ?? "—", update.after.note ?? "—"))
                .font(.caption)
            }
            ForEach((update.after.typedAttributes ?? [:]).keys.sorted(), id: \.self) { id in
              if update.before.typedAttributes?[id] != update.after.typedAttributes?[id],
                let value = update.after.typedAttributes?[id]
              {
                Text(
                  L10n.text(
                    "Attribute %@: %@ %@", id, value.date ?? value.limit ?? "—",
                    value.relationalOperator ?? "")
                ).font(.caption)
              }
            }
            ForEach(update.after.prices.filter { !update.before.prices.contains($0) }, id: \.date) {
              price in
              let old = update.before.prices.first { $0.date == price.date }?.value ?? "—"
              Text(L10n.text("Quote %@: %@ → %@", price.date, old, price.value)).font(.caption)
            }
          }
        }
        ForEach(Array(preview.warnings.enumerated()), id: \.offset) { _, warning in
          Text(warning).foregroundStyle(.secondary)
        }
        ForEach(Array(preview.errors.enumerated()), id: \.offset) { _, error in
          Text(error).foregroundStyle(.red)
        }
        Button(L10n.text("Apply all changes")) {
          guard current, let captured = session else {
            message = L10n.text("The portfolio has changed. Read the file again.")
            return
          }
          if model.commitSecurityCSV(
            preview, expectedRevision: captured.revision, expectedIdentity: captured.identity)
          {
            self.preview = nil
            session = nil
            text = ""
            filename = ""
            message = L10n.text("Security data imported.")
            mappingEdited = false
          } else {
            message = model.error
          }
        }.disabled(
          !current || !preview.errors.isEmpty
            || (preview.created.isEmpty && preview.updates.isEmpty))
      }
      if let message { Text(message).font(.caption) }
    }
    .trackPortfolioDraft(session != nil || mappingEdited, in: model)
  }
  private func chooseFile() {
    guard model.databaseReady else { return }
    let captured = SecurityCSVImportSession(
      document: model.document,
      identity: model.documentIdentity, revision: model.documentRevision)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      guard
        captured.isCurrent(
          identity: model.documentIdentity, revision: model.documentRevision,
          databaseReady: model.databaseReady)
      else {
        throw PortfolioIOError.invalid(
          L10n.text("The portfolio changed while the file picker was open. Choose the file again."))
      }
      let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard bytes <= 10 * 1024 * 1024 else {
        throw PortfolioIOError.invalid(L10n.text("The CSV file exceeds the 10 MB limit."))
      }
      let data = try Data(contentsOf: url)
      guard data.count <= 10 * 1024 * 1024, let content = String(data: data, encoding: .utf8) else {
        throw PortfolioIOError.invalid(L10n.text("Use a UTF-8 CSV file no larger than 10 MB."))
      }
      guard
        captured.isCurrent(
          identity: model.documentIdentity, revision: model.documentRevision,
          databaseReady: model.databaseReady)
      else {
        throw PortfolioIOError.invalid(
          L10n.text("The portfolio has changed. Choose the file again."))
      }
      let validKeys = Set(
        baseFields.map(\.0)
          + (captured.document.securityAttributeDefinitions ?? [])
          .filter { $0.target == "name.abuchen.portfolio.model.Security" }
          .map { "attribute:" + $0.id })
      columnNames = columnNames.filter { validKeys.contains($0.key) }
      text = content
      filename = url.lastPathComponent
      session = captured
      preview = nil
      message = nil
    } catch {
      text = ""
      filename = ""
      preview = nil
      session = nil
      message = error.localizedDescription
    }
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}
