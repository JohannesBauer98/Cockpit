import AppKit
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

struct PositionCSVImportPanel: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @State private var session: Session?
  @State private var accountId = ""
  @State private var portfolioId = ""
  @State private var columns: [String: String] = [:]
  @State private var delimiter = ""
  @State private var decimal = ","
  @State private var preview: PositionCSVPreview?
  @State private var includedDuplicates: Set<String> = []
  @State private var showPurchases = false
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
      PanelTitle(
        L10n.text("Bestandsliste aus CSV"),
        L10n.text("Käufe mit Belastung des gewählten Kontos übernehmen"))
      Text(
        L10n.text(
          "Jede Zeile erzeugt einen Kauf im Depot und eine passende Kontobelastung. Der CSV-Wert ist der gesamte Kaufbetrag für die Zeile. Ein optionaler Kurs wird als historischer Kurs gespeichert."
        )
      )
        .font(.caption).foregroundStyle(.secondary)
      HStack {
        Button(L10n.text("Bestandsliste wählen …"), action: chooseFile)
          .disabled(!model.databaseReady || model.document.accounts.isEmpty || model.document.portfolios.isEmpty)
          .accessibilityIdentifier("positionCSV.choose")
        if let session { Text(session.filename).font(.caption).lineLimit(1) }
      }
      if model.databaseReady && (model.document.accounts.isEmpty || model.document.portfolios.isEmpty) {
        Text(L10n.text("Lege vor dem Import ein Konto in der Kaufwährung und ein Depot an."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if let session {
        options(session).disabled(!isCurrent)
        if !isCurrent {
          Text(L10n.text("Das Portfolio wurde geändert. Wähle die Datei erneut aus.")).foregroundStyle(.orange)
        }
        if let preview { review(preview, session: session) }
      }
      if let message { Text(message).font(.caption) }
    }
    .trackPortfolioDraft(session != nil, in: model)
  }

  private func options(_ session: Session) -> some View {
    let labels = BookingImportLabels(session.document)
    return VStack(alignment: .leading, spacing: 9) {
      HStack {
        Picker(L10n.text("Zielkonto"), selection: $accountId) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(session.document.accounts) { Text(labels.account($0.id)).tag($0.id) }
        }.accessibilityIdentifier("positionCSV.account")
        Picker(L10n.text("Zieldepot"), selection: $portfolioId) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(visibility.portfolios(in: session.document, retaining: [portfolioId])) {
            Text(assetStatusLabel(labels.portfolio($0.id), retired: $0.retired)).tag($0.id)
          }
        }.accessibilityIdentifier("positionCSV.portfolio")
      }
      DisclosureGroup(L10n.text("CSV-Spalten und Trennzeichen")) {
        Text(
          L10n.text(
            "Wert und Stück sowie eine Wertpapierkennung oder ein Name sind erforderlich. Leere Zuordnungen verwenden die angezeigten Standardüberschriften."
          )
        )
          .font(.caption).foregroundStyle(.secondary)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)]) {
          ForEach(fields, id: \.0) { key, title in
            TextField(title, text: Binding(
              get: { columns[key] ?? "" },
              set: { columns[key] = $0; preview = nil }))
          }
        }
        HStack {
          Picker(L10n.text("Feldtrenner"), selection: $delimiter) {
            Text(L10n.text("Automatisch")).tag("")
            Text(L10n.text("Semikolon")).tag(";")
            Text(L10n.text("Tabulator")).tag("\t")
            Text(L10n.text("Komma")).tag(",")
          }
          Picker(L10n.text("Dezimaltrennzeichen"), selection: $decimal) {
            Text(L10n.text("Komma")).tag(",")
            Text(L10n.text("Punkt")).tag(".")
          }
        }
      }
      Button(L10n.text("Vorschau erstellen")) {
        guard isCurrent, let account = session.document.accounts.first(where: { $0.id == accountId }),
          let portfolio = session.document.portfolios.first(where: { $0.id == portfolioId })
        else { return }
        let candidate = parsePositionCSV(
          session.content, document: session.document, account: account, portfolio: portfolio,
          mapping: .init(columns: columns, delimiter: delimiter.first, decimalSeparator: decimal.first))
        includedDuplicates = []
        showPurchases = !candidate.possibleDuplicatePurchaseIds.isEmpty
        preview = candidate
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
    let selection = preview.selection(includingDuplicates: includedDuplicates)
    let securities = Dictionary(
      (session.document.securities + preview.securities).map { ($0.id, $0.name) },
      uniquingKeysWith: { first, _ in first })
    return VStack(alignment: .leading, spacing: 6) {
      Text(
        L10n.text(
          "Ausgewählte Käufe: %@ · Neue Wertpapiere: %@ · Wertpapiere mit Kursänderungen: %@",
          String(selection.transactions.count / 2), String(selection.securities.count),
          String(selection.securityUpdates.count))
      )
        .font(.subheadline)
      if !preview.possibleDuplicatePurchaseIds.isEmpty {
        Text(
          L10n.text(
            "Mögliche Dubletten: %@. Sie sind zunächst abgewählt. Wähle einen Kauf nur aus, wenn er zusätzlich gebucht werden soll.",
            String(preview.possibleDuplicatePurchaseIds.count))
        )
          .font(.caption).foregroundStyle(.secondary)
      }
      if !purchases.isEmpty {
        DisclosureGroup(L10n.text("Einzelne Käufe und Kontobelastungen"), isExpanded: $showPurchases) {
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
              ForEach(purchases) { row in
                let name = row.securityId.flatMap { securities[$0] } ?? L10n.text("Unbekanntes Wertpapier")
                let label = purchaseLabel(row, name: name)
                if preview.possibleDuplicatePurchaseIds.contains(row.id) {
                  Toggle(L10n.text("Mögliche Dublette übernehmen · %@", label), isOn: duplicateSelection(row.id))
                    .font(.caption).accessibilityIdentifier("positionCSV.duplicate")
                } else {
                  Text(label).font(.caption).textSelection(.enabled)
                }
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(height: min(240, CGFloat(purchases.count) * 34))
        }
      }
      ForEach(selection.securities.filter { !$0.prices.isEmpty }) { security in
        ForEach(security.prices, id: \.date) { price in
          Text(
            L10n.text(
              "%@ · neuer Kurs am %@ · %@", security.name, WorkbenchFormat.dayLabel(price.date),
              WorkbenchFormat.quote(price.value, security.currency))
          )
            .font(.caption)
        }
      }
      ForEach(selection.securityUpdates, id: \.before.id) { update in
        ForEach(update.after.prices.filter { !update.before.prices.contains($0) }, id: \.date) { price in
          let previous = update.before.prices.first { $0.date == price.date }
            .map { WorkbenchFormat.quote($0.value, update.before.currency) + " → " } ?? ""
          Text(
            L10n.text(
              "%@ · Kurs am %@ · %@%@", update.before.name, WorkbenchFormat.dayLabel(price.date),
              previous, WorkbenchFormat.quote(price.value, update.before.currency))
          )
            .font(.caption)
        }
      }
      ForEach(Array(preview.warnings.enumerated()), id: \.offset) { _, warning in
        Text(warning).font(.caption).foregroundStyle(.secondary)
      }
      if !preview.errors.isEmpty {
        Text(L10n.text("Korrigiere die Datei, bevor du diese Bestandsliste übernimmst.")).foregroundStyle(.red)
        ForEach(Array(preview.errors.enumerated()), id: \.offset) { _, error in
          Text(error).font(.caption).foregroundStyle(.red)
        }
      }
      Button(L10n.text("Käufe mit Kontobelastung übernehmen")) {
        guard isCurrent else { return }
        if model.commitPositionCSV(
          preview, includingDuplicates: includedDuplicates,
          expectedRevision: session.stamp.revision, expectedIdentity: session.stamp.identity)
        {
          self.session = nil
          self.preview = nil
          message = L10n.text("Bestandsliste übernommen.")
        } else {
          message = model.error
        }
      }.disabled(!isCurrent || !preview.errors.isEmpty || selection.transactions.isEmpty)
        .accessibilityIdentifier("positionCSV.commit")
    }
  }

  private func purchaseLabel(_ row: PortfolioCore.Transaction, name: String) -> String {
    let date = WorkbenchFormat.dayLabel(row.date)
    let time = WorkbenchFormat.transactionTime(row.date)
    let dateTime = time.isEmpty || time == "00:00:00" ? date : "\(date) · \(time)"
    let details = L10n.text(
      "%@ · %@ · %@ Stück · %@", dateTime, name, WorkbenchFormat.number(row.shares),
      WorkbenchFormat.money(row.amount, row.currency))
    return row.note.map { "\(details) · \($0)" } ?? details
  }

  private func duplicateSelection(_ id: String) -> Binding<Bool> {
    Binding(
      get: { includedDuplicates.contains(id) },
      set: { included in
        if included { includedDuplicates.insert(id) } else { includedDuplicates.remove(id) }
      })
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
      guard size <= limit else {
        throw PortfolioIOError.invalid(L10n.text("Die CSV darf höchstens 10 MB groß sein."))
      }
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      let data = try handle.read(upToCount: limit + 1) ?? Data()
      guard data.count <= limit, let content = String(data: data, encoding: .utf8) else {
        throw PortfolioIOError.invalid(L10n.text("Bitte eine UTF-8-CSV mit höchstens 10 MB verwenden."))
      }
      guard model.databaseReady, stamp == DocumentStamp(model) else {
        throw PortfolioIOError.invalid(L10n.text("Das Portfolio wurde während der Dateiauswahl geändert."))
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
