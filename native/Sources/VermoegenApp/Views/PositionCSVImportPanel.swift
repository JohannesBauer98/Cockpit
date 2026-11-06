import AppKit
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

struct PositionCSVImportPanel: View {
  @ObservedObject var model: AppModel
  @State private var session: Session?
  @State private var accountId = ""
  @State private var portfolioId = ""
  @State private var columns: [String: String] = [:]
  @State private var delimiter = ""
  @State private var decimal = ","
  @State private var preview: PositionCSVPreview?
  @State private var message: String?

  private struct Session {
    let document: PortfolioDocument
    let stamp: DocumentStamp
    let filename: String
    let content: String
  }

  private let fields = [
    ("date", "Datum"), ("time", "Uhrzeit"), ("isin", "ISIN"), ("wkn", "WKN"),
    ("ticker", "Ticker-Symbol"), ("name", "Wertpapiername"), ("value", "Wert"),
    ("currency", "Währung"), ("shares", "Stück"), ("note", "Notiz"),
    ("quoteDate", "Kursdatum"), ("quote", "Kurs"), ("account", "Konto"), ("portfolio", "Depot"),
  ]

  private var isCurrent: Bool {
    model.databaseReady && session?.stamp == DocumentStamp(model)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      PanelTitle("Bestandsliste aus CSV", "Käufe mit Belastung des gewählten Kontos übernehmen")
      Text("Jede Zeile erzeugt einen Kauf im Depot und eine passende Kontobelastung. Der CSV-Wert ist der gesamte Kaufbetrag für die Zeile. Ein optionaler Kurs wird als historischer Kurs gespeichert.")
        .font(.caption).foregroundStyle(.secondary)
      HStack {
        Button("Bestandsliste wählen …", action: chooseFile)
          .disabled(!model.databaseReady || model.document.accounts.isEmpty || model.document.portfolios.isEmpty)
          .accessibilityIdentifier("positionCSV.choose")
        if let session { Text(session.filename).font(.caption).lineLimit(1) }
      }
      if model.databaseReady && (model.document.accounts.isEmpty || model.document.portfolios.isEmpty) {
        Text("Lege vor dem Import ein Konto in der Kaufwährung und ein Depot an.")
          .font(.caption).foregroundStyle(.secondary)
      }
      if let session {
        options(session).disabled(!isCurrent)
        if !isCurrent {
          Text("Das Portfolio wurde geändert. Wähle die Datei erneut aus.").foregroundStyle(.orange)
        }
        if let preview { review(preview, session: session) }
      }
      if let message { Text(message).font(.caption) }
    }
  }

  private func options(_ session: Session) -> some View {
    let labels = BookingImportLabels(session.document)
    return VStack(alignment: .leading, spacing: 9) {
      HStack {
        Picker("Zielkonto", selection: $accountId) {
          Text("Bitte wählen").tag("")
          ForEach(session.document.accounts) { Text(labels.account($0.id)).tag($0.id) }
        }.accessibilityIdentifier("positionCSV.account")
        Picker("Zieldepot", selection: $portfolioId) {
          Text("Bitte wählen").tag("")
          ForEach(session.document.portfolios) { Text(labels.portfolio($0.id)).tag($0.id) }
        }.accessibilityIdentifier("positionCSV.portfolio")
      }
      DisclosureGroup("CSV-Spalten und Trennzeichen") {
        Text("Wert und Stück sowie eine Wertpapierkennung oder ein Name sind erforderlich. Leere Zuordnungen verwenden die angezeigten Standardüberschriften.")
          .font(.caption).foregroundStyle(.secondary)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)]) {
          ForEach(fields, id: \.0) { key, title in
            TextField(title, text: Binding(
              get: { columns[key] ?? "" },
              set: { columns[key] = $0; preview = nil }))
          }
        }
        HStack {
          Picker("Feldtrenner", selection: $delimiter) {
            Text("Automatisch").tag("")
            Text("Semikolon").tag(";")
            Text("Tabulator").tag("\t")
            Text("Komma").tag(",")
          }
          Picker("Dezimaltrennzeichen", selection: $decimal) {
            Text("Komma").tag(",")
            Text("Punkt").tag(".")
          }
        }
      }
      Button("Vorschau erstellen") {
        guard isCurrent, let account = session.document.accounts.first(where: { $0.id == accountId }),
          let portfolio = session.document.portfolios.first(where: { $0.id == portfolioId })
        else { return }
        preview = parsePositionCSV(
          session.content, document: session.document, account: account, portfolio: portfolio,
          mapping: .init(columns: columns, delimiter: delimiter.first, decimalSeparator: decimal.first))
        message = nil
      }.disabled(accountId.isEmpty || portfolioId.isEmpty)
        .accessibilityIdentifier("positionCSV.preview")
    }
    .onChange(of: accountId) { _, _ in preview = nil }
    .onChange(of: portfolioId) { _, _ in preview = nil }
    .onChange(of: delimiter) { _, _ in preview = nil }
    .onChange(of: decimal) { _, _ in preview = nil }
  }

  private func review(_ preview: PositionCSVPreview, session: Session) -> some View {
    let purchases = preview.transactions.filter { $0.ownerType == "portfolio" }
    let securities = Dictionary(
      (session.document.securities + preview.securities).map { ($0.id, $0.name) },
      uniquingKeysWith: { first, _ in first })
    return VStack(alignment: .leading, spacing: 6) {
      Text("\(purchases.count) Käufe · \(preview.securities.count) neue Wertpapiere · \(preview.securityUpdates.count) bestehende Wertpapiere mit Kursänderungen")
        .font(.subheadline)
      if !purchases.isEmpty {
        DisclosureGroup("Einzelne Käufe und Kontobelastungen") {
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
              ForEach(purchases) { row in
                let name = row.securityId.flatMap { securities[$0] } ?? "Unbekanntes Wertpapier"
                Text("\(row.date) · \(name) · \(row.shares) Stück · \(row.amount) \(row.currency)")
                  .font(.caption).textSelection(.enabled)
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(height: min(240, CGFloat(purchases.count) * 24))
        }
      }
      ForEach(preview.securities.filter { !$0.prices.isEmpty }) { security in
        ForEach(security.prices, id: \.date) { price in
          Text("\(security.name) · neuer Kurs am \(price.date) · \(price.value) \(security.currency)")
            .font(.caption)
        }
      }
      ForEach(preview.securityUpdates, id: \.before.id) { update in
        ForEach(update.after.prices.filter { !update.before.prices.contains($0) }, id: \.date) { price in
          let previous = update.before.prices.first { $0.date == price.date }?.value
          Text("\(update.before.name) · Kurs am \(price.date) · \(previous.map { "\($0) → " } ?? "")\(price.value) \(update.after.currency)")
            .font(.caption)
        }
      }
      ForEach(Array(preview.warnings.enumerated()), id: \.offset) { _, warning in
        Text(warning).font(.caption).foregroundStyle(.secondary)
      }
      if !preview.errors.isEmpty {
        Text("Korrigiere die Datei, bevor du diese Bestandsliste übernimmst.").foregroundStyle(.red)
        ForEach(Array(preview.errors.enumerated()), id: \.offset) { _, error in
          Text(error).font(.caption).foregroundStyle(.red)
        }
      }
      Button("Käufe mit Kontobelastung übernehmen") {
        guard isCurrent else { return }
        if model.commitPositionCSV(
          preview, expectedRevision: session.stamp.revision, expectedIdentity: session.stamp.identity)
        {
          self.session = nil
          self.preview = nil
          message = "Bestandsliste übernommen."
        } else {
          message = model.error
        }
      }.disabled(!isCurrent || !preview.errors.isEmpty || purchases.isEmpty)
        .accessibilityIdentifier("positionCSV.commit")
    }
  }

  private func chooseFile() {
    guard model.databaseReady else { return }
    let document = model.document
    let stamp = DocumentStamp(model)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let limit = 10 * 1024 * 1024
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard size <= limit else { throw PortfolioIOError.invalid("Die CSV darf höchstens 10 MB groß sein.") }
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      let data = try handle.read(upToCount: limit + 1) ?? Data()
      guard data.count <= limit, let content = String(data: data, encoding: .utf8) else {
        throw PortfolioIOError.invalid("Bitte eine UTF-8-CSV mit höchstens 10 MB verwenden.")
      }
      guard model.databaseReady, stamp == DocumentStamp(model) else {
        throw PortfolioIOError.invalid("Das Portfolio wurde während der Dateiauswahl geändert.")
      }
      session = Session(document: document, stamp: stamp, filename: url.lastPathComponent, content: content)
      accountId = ""
      portfolioId = ""
      preview = nil
      message = nil
    } catch {
      session = nil
      preview = nil
      message = error.localizedDescription
    }
  }
}
