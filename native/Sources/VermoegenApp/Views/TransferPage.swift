import AppKit
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

struct TransferPage: View {
  @ObservedObject var model: AppModel
  @State private var restore = false
  @State private var restoreStamp: DocumentStamp?

  var body: some View {
    PageTitle(
      L10n.text("Import & Export"),
      L10n.text("Portfolio, Buchungen und Wertpapierdaten lokal austauschen."))
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        ActionLine(
          symbol: "doc.badge.plus", title: L10n.text("Portfolio importieren"),
          detail: L10n.text(
            "Wertpapiere, Konten, Depots, Buchungen und Einstellungen aus einer PP-XML-Datei übernehmen."
          )
        ) {
          Button(L10n.text("XML-Datei auswählen …"), action: model.chooseImport)
            .buttonStyle(.borderedProminent)
        }
        DataWarnings(title: L10n.text("Importhinweise"), messages: model.document.warnings)
      }.padding(WorkbenchStyle.panelInset)
    }
    BookingImportPanel(model: model, kind: .pdf)
    FinancialContent {
      Panel { PositionCSVImportPanel(model: model).padding(WorkbenchStyle.panelInset) }
      Panel { SecurityCSVImportPanel(model: model).padding(WorkbenchStyle.panelInset) }
        .id(model.documentIdentity)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Daten exportieren"),
          L10n.text("Für Portfolio Performance, Tabellen oder eine lokale Sicherung"))
        ActionLine(
          symbol: "doc.text", title: L10n.text("Portfolio-Performance-XML"),
          detail: L10n.text("Portfolio im Austauschformat speichern.")
        ) {
          Button(L10n.text("XML exportieren …"), action: model.chooseExport)
        }
        Divider()
        ActionLine(
          symbol: "tablecells", title: L10n.text("Buchungsjournal als CSV"),
          detail: L10n.text("Buchungen zur Auswertung in Tabellenprogrammen speichern.")
        ) {
          Button(L10n.text("CSV exportieren …"), action: exportBookings)
        }
        Divider()
        ActionLine(
          symbol: "externaldrive", title: L10n.text("Datenbanksicherung"),
          detail: L10n.text("SQLite-Sicherung des lokalen Portfolios erstellen.")
        ) {
          Button(L10n.text("Sicherung speichern …"), action: model.chooseBackup)
          Button(L10n.text("Wiederherstellen …")) {
            restoreStamp = DocumentStamp(model)
            restore = true
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    Color.clear.frame(height: 0).confirmationDialog(
      L10n.text("Datenbanksicherung wiederherstellen?"), isPresented: $restore, titleVisibility: .visible
    ) {
      Button(L10n.text("Sicherung auswählen"), role: .destructive) {
        if let restoreStamp { model.chooseRestore(expected: restoreStamp) }
      }
      Button(L10n.text("Abbrechen"), role: .cancel) {}
    } message: {
      Text(
        L10n.text(
          "Die Sicherung ersetzt die geöffneten Portfoliodaten. Der bisherige Stand ist über den Änderungsverlauf erreichbar."
        )
      )
    }
  }

  private func exportBookings() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Buchungen.csv"
    if panel.runModal() == .OK, let url = panel.url {
      do {
        try exportCSV(model.document).write(to: url, atomically: true, encoding: .utf8)
        model.status = L10n.text("Buchungsjournal exportiert")
      } catch { model.error = error.localizedDescription }
    }
  }
}

struct ContextualBookingImportPage: View {
  @ObservedObject var model: AppModel
  let launch: BookingImportLaunch
  let back: () -> Void
  let openGeneralImport: () -> Void

  var body: some View {
    Button(action: back) {
      Label(L10n.text("Zurück zu Konto oder Depot"), systemImage: "chevron.left")
    }.buttonStyle(.borderless)
    PageTitle(
      title: L10n.text("Buchungen importieren"),
      subtitle: L10n.text("Prüfe die vorausgewählten Ziele und bestätige die Buchungen in der Vorschau.")
    ) {
      Button(L10n.text("Alle Importfunktionen"), action: openGeneralImport)
    }
    if model.databaseReady,
      let targets = launch.initialTargets(in: model.document, project: model.documentIdentity)
    {
      let kind: ImportKind =
        switch launch.format {
        case .csv: .csv
        case .pdf: .pdf
        }
      BookingImportPanel(
        model: model, kind: kind, initialTargets: targets, project: launch.project
      ).id(launch.id)
    } else {
      DataWarnings(
        title: L10n.text("Importziel nicht verfügbar"),
        messages: [L10n.text("Öffne ein vorhandenes Konto oder Depot und starte den Import erneut.")])
    }
  }
}

struct ActionLine<Action: View>: View {
  let symbol: String
  let title: String
  let detail: String
  @ViewBuilder var action: () -> Action

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 14) {
        heading
        Spacer(minLength: 8)
        HStack(spacing: 8) { action() }
      }
      VStack(alignment: .leading, spacing: 10) {
        heading
        HStack(spacing: 8) { action() }
      }
    }
  }

  private var heading: some View {
    HStack(spacing: 10) {
      Image(systemName: symbol)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 33, height: 33)
        .background(WorkbenchStyle.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }
    }
  }
}

private enum ImportKind: String, CaseIterable, Identifiable, Sendable {
  case csv = "CSV-Buchungen"
  case xtb = "XTB Cash Operations (CSV)"
  case tradeRepublic = "Trade Republic (CSV)"
  case pdf = "Wertpapierabrechnungen (PDF)"
  case flex = "Interactive Brokers Flex XML"
  var id: Self { self }
  var title: String { L10n.text(rawValue) }
  var formats: [UTType] {
    switch self {
    case .csv, .xtb, .tradeRepublic: [.commaSeparatedText, .tabSeparatedText]
    case .pdf: [.pdf]
    case .flex: [.xml]
    }
  }
  var detail: String {
    switch self {
    case .csv:
      L10n.text(
        "CSV mit Spaltenüberschriften für Datum, Typ und Betrag. Abweichende Spalten lassen sich zuordnen."
      )
    case .tradeRepublic:
      L10n.text("Transaktionsexport von Trade Republic mit Datum, Kategorie, Typ, Betrag und Währung.")
    case .xtb:
      L10n.text("XTB-Export aus Cash Operations. Der Dateiname beginnt mit der Kontowährung, zum Beispiel EUR_Konto.csv.")
    case .flex: L10n.text("Export aus einer Flex Query mit Trades und Cash Transactions.")
    case .pdf:
      L10n.text("""
      Trade Republic: geprüfte Käufe, Verkäufe, Sparpläne, Dividenden, Zinsen und belastete \
      Vorabpauschalen. Weitere Beispiele für unterstützte Banken und Broker: Baader Bank, Scalable Capital, ING, DKB, \
      comdirect, Consorsbank, S Broker/Sparkasse, Commerzbank, Postbank, Flatex / FinTech Group Bank, \
      N26, Deutsche Bank, DAB, Onvista, DEGIRO, C24, Alpac Capital, Bank11, Bundesschatz, \
      Raisin Bank, Ford Money, Openbank, Tradegate, VW Bank, Upvest und Robinhood. Die Unterstützung ist auf geprüfte Belegvarianten begrenzt. \
      Prüfe Stücke, Gebühren, Steuern und Fremdwährungen in den Buchungsdetails vor der Übernahme.
      """)
    }
  }
}

private let csvColumns: [(String, String)] = [
  ("date", "Datum"), ("type", "Typ"), ("amount", "Betrag"), ("currency", "Währung"),
  ("security", "Wertpapier"), ("isin", "ISIN"), ("ticker", "Ticker"), ("shares", "Stück"),
  ("fee", "Gebühren"), ("tax", "Steuern"), ("owner", "Konto/Depot"), ("note", "Notiz"),
  ("gross", "Bruttobetrag"), ("currencyGross", "Bruttowährung"), ("exchangeRate", "Wechselkurs"),
  ("account", "Konto"), ("account2nd", "Gegenkonto"),
  ("portfolio", "Depot"), ("portfolio2nd", "Gegendepot"),
]

private struct BookingPreview: Identifiable {
  let id = UUID()
  let source: ImportPreview
  let document: DocumentStamp
  let duplicates: Set<String>
}

private struct BookingImportOptions: Equatable {
  var kind: ImportKind
  var account: String
  var portfolio: String
  var currencyAccounts: [String: String] = [:]
  var csvTransferMode: BookingCSVTransferMode = .none
  var secondaryAccount = ""
  var pdfTransferAccount = ""
  var secondaryPortfolio = ""
  var columns: [String: String] = [:]
  var delimiter = ""
  var decimal = ""
}

private struct BookingImportPanel: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  private let initialTargets: BookingImportTargets?
  private let project: UUID
  @AppStorage("bookingCSVPresetsV1") private var storedCSVPresets = Data()
  @State private var presetName = ""
  @State private var options: BookingImportOptions
  @State private var committedOptions: BookingImportOptions
  @State private var urls: [URL] = []
  @State private var loading = false
  @State private var error: String?
  @State private var preview: BookingPreview?
  @State private var pdfRequest: PDFImportRequest?
  @State private var pdfPreview: PDFImportSheetItem?

  init(
    model: AppModel, kind: ImportKind = .csv, initialTargets: BookingImportTargets? = nil,
    project: UUID? = nil
  ) {
    self.model = model
    self.initialTargets = initialTargets
    self.project = project ?? model.documentIdentity
    let options = BookingImportOptions(
      kind: kind, account: initialTargets?.accountId ?? "",
      portfolio: initialTargets?.portfolioId ?? "")
    _options = State(initialValue: options)
    _committedOptions = State(initialValue: options)
  }

  private var hasCurrentProject: Bool {
    model.databaseReady && model.documentIdentity == project
  }

  var body: some View {
    let request = pdfRequest
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        PanelTitle(
          L10n.text("Buchungen importieren"),
          L10n.text("PDF-Abrechnungen, Buchungs-CSV und Flex-Berichte"))
        HStack {
          Picker(L10n.text("Dateiformat"), selection: $options.kind) {
            ForEach(initialTargets == nil ? ImportKind.allCases : [.csv, .pdf]) {
              Text($0.title).tag($0)
            }
          }
          .frame(maxWidth: 330)
          .disabled(loading || pdfRequest != nil)
          Spacer(minLength: 0)
        }
        if model.document.accounts.isEmpty
          && !(options.kind == .csv && !model.document.portfolios.isEmpty) {
          ActionLine(
            symbol: "building.columns", title: L10n.text("Zielkonto anlegen"),
            detail: L10n.text("Für den Import ist ein Konto in der Buchungswährung erforderlich.")
          ) {
            Button(L10n.text("Zu Konten & Depots")) { model.selection = .accounts }
          }
        } else {
          FinancialContent { importForm }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    .sheet(item: $preview) { item in
      FinancialPreview {
        BookingPreviewSheet(preview: item, model: model, onCommit: finishImport)
      }
    }
    .sheet(item: $pdfPreview) { item in
      FinancialPreview {
        PDFImportPreviewSheet(item: item, model: model, onCommit: finishImport)
      }
    }
    .task(id: request?.id) {
      if let request { await analyzePDF(request) }
    }
    .onChange(of: options.account) { _, _ in options.pdfTransferAccount = "" }
    .onChange(of: options.kind) { _, _ in
      options.pdfTransferAccount = ""
      urls = []
      error = nil
    }
    .trackPortfolioDraft(!urls.isEmpty || options != committedOptions, in: model)
  }

  private var importForm: some View {
    let labels = BookingImportLabels(model.document)
    let kind = options.kind
    return VStack(alignment: .leading, spacing: 11) {
      HStack(spacing: 10) {
        Button(action: pickFile) {
          Label(
            kind == .pdf ? L10n.text("PDF-Dateien wählen …") : L10n.text("Datei wählen …"),
            systemImage: "folder")
        }
        if let first = urls.first {
          Text(urls.count == 1 ? first.lastPathComponent : L10n.text("%@ PDF-Dateien", String(urls.count)))
            .font(.subheadline).lineLimit(1)
            .help(urls.map(\.lastPathComponent).joined(separator: "\n"))
        } else {
          Text(L10n.text("Keine Datei ausgewählt")).font(.subheadline).foregroundStyle(.secondary)
        }
      }
      .disabled(loading || pdfRequest != nil)
      if kind == .pdf {
        DisclosureGroup(L10n.text("Unterstützte Belege")) {
          Text(kind.detail).font(.caption).foregroundStyle(.secondary).padding(.top, 5)
        }
        TradeRepublicCorrectionAction(model: model, accountId: options.account)
          .disabled(loading || pdfRequest != nil)
      } else {
        Text(kind.detail).font(.caption).foregroundStyle(.secondary)
      }
      Divider()
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 16) { targetPickers(labels) }
        VStack(alignment: .leading, spacing: 8) { targetPickers(labels) }
      }.disabled(loading || pdfRequest != nil)
      if let initialTargets, initialTargets.portfolioId == options.portfolio,
        initialTargets.accountId == nil,
        options.account.isEmpty
      {
        Text(
          kind == .csv
            ? L10n.text(
              "Ohne Konto können Ein-/Auslieferungen und Depotüberträge übernommen werden. Käufe, Verkäufe und Kontobuchungen benötigen ein Zielkonto."
            )
            : L10n.text("Für dieses Depot ist kein Verrechnungskonto verfügbar. Wähle ein Zielkonto.")
        )
          .font(.caption).foregroundStyle(.secondary)
      }
      if kind == .pdf, let primary = model.document.accounts.first(where: { $0.id == options.account }) {
        let candidates = model.document.accounts.filter { $0.id != primary.id && $0.currency == primary.currency }
        if !candidates.isEmpty {
          DisclosureGroup(L10n.text("Überträge aus PDF")) {
            Picker(L10n.text("Gegenkonto"), selection: $options.pdfTransferAccount) {
              Text(L10n.text("Kein Gegenkonto gewählt")).tag("")
              ForEach(candidates) { Text(labels.account($0.id)).tag($0.id) }
            }
            Text(L10n.text("Wähle bei Umbuchungen das zweite beteiligte Konto in derselben Währung."))
              .font(.caption).foregroundStyle(.secondary)
          }.disabled(loading || pdfRequest != nil)
        }
      }
      if kind == .flex || kind == .pdf {
        currencyAccountMapping(labels, title: kind == .flex
          ? L10n.text("IB-Konten nach Buchungswährung") : L10n.text("PDF-Konten nach Buchungswährung"))
          .disabled(loading || pdfRequest != nil)
      }
      if kind == .csv {
        csvTransferOptions(labels).disabled(loading || pdfRequest != nil)
        DisclosureGroup(L10n.text("CSV-Spalten und Trennzeichen")) {
          Text(L10n.text("Leere Felder verwenden die angezeigten Standardüberschriften.")).font(.caption)
            .foregroundStyle(.secondary)
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 7)], spacing: 6) {
            ForEach(csvColumns, id: \.0) { key, title in
              TextField(
                title, text: Binding(
                  get: { options.columns[key] ?? "" },
                  set: { options.columns[key] = $0.isEmpty ? nil : $0 }))
            }
          }.padding(.vertical, 5)
          Text(
            L10n.text(
              "Mit Bruttobetrag und Bruttowährung rechnet der Kurs in die Buchungswährung um. Bei Dividenden, Steuern und Gebühren mit bekanntem Fremdwährungswertpapier kann nur der Wechselkurs angegeben werden. Dann rechnet er von der Buchungs- in die Wertpapierwährung. Ohne Zielkonto sind Ein-/Auslieferungen und Depotüberträge möglich."
            )
          ).font(.caption).foregroundStyle(.secondary)
          HStack {
            Picker(L10n.text("Spaltentrenner"), selection: $options.delimiter) {
              Text(L10n.text("Automatisch")).tag("")
              Text(L10n.text("Semikolon")).tag(";")
              Text(L10n.text("Komma")).tag(",")
              Text(L10n.text("Tabulator")).tag("\t")
            }
            Picker(L10n.text("Dezimaltrennzeichen"), selection: $options.decimal) {
              Text(L10n.text("Automatisch")).tag("")
              Text(L10n.text("Komma")).tag(",")
              Text(L10n.text("Punkt")).tag(".")
            }
          }
          csvPresetControls
        }.disabled(loading)
      }
      Divider()
      HStack {
        if loading || pdfRequest != nil { ProgressView().controlSize(.small) }
        if let request = pdfRequest {
          Text(L10n.text("%@ PDF-Dateien werden geprüft …", String(request.urls.count)))
            .font(.caption).foregroundStyle(.secondary)
          Button(L10n.text("Abbrechen")) { pdfRequest = nil }
        }
        if let error {
          Label(error, systemImage: "exclamationmark.circle")
            .foregroundStyle(WorkbenchStyle.negative).font(.subheadline)
        }
        Spacer()
        Button(action: analyze) {
          Label(L10n.text("Importvorschau erstellen"), systemImage: "doc.text.magnifyingglass")
        }
        .buttonStyle(.borderedProminent)
        .disabled(
          urls.isEmpty || (options.account.isEmpty && !(kind == .csv && !options.portfolio.isEmpty))
            || loading || pdfRequest != nil)
      }
    }
  }

  @ViewBuilder private func targetPickers(_ labels: BookingImportLabels) -> some View {
    Picker(L10n.text("Zielkonto"), selection: $options.account) {
      Text(options.kind == .csv ? L10n.text("Ohne Konto · nur Depotbewegungen") : L10n.text("Bitte wählen")).tag("")
      ForEach(model.document.accounts) { Text(labels.account($0.id)).tag($0.id) }
    }
    Picker(L10n.text("Zieldepot"), selection: $options.portfolio) {
      Text(BookingImportLabels.noPortfolio).tag("")
      ForEach(visibility.portfolios(in: model.document, retaining: [options.portfolio])) {
        Text(assetStatusLabel(labels.portfolio($0.id), retired: $0.retired)).tag($0.id)
      }
    }
  }

  private func csvTransferOptions(_ labels: BookingImportLabels) -> some View {
    DisclosureGroup(L10n.text("Überträge aus CSV")) {
      Picker(L10n.text("Übertragsart"), selection: $options.csvTransferMode) {
        ForEach(BookingCSVTransferMode.allCases) { Text($0.title).tag($0) }
      }
      switch options.csvTransferMode {
      case .none:
        Text(L10n.text("Für Umbuchungen und Depotüberträge wähle hier die Art und das zweite Ziel aus."))
          .font(.caption).foregroundStyle(.secondary)
      case .account:
        Picker(L10n.text("Gegenkonto"), selection: $options.secondaryAccount) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(model.document.accounts) { Text(labels.account($0.id)).tag($0.id) }
        }
        Text(
          L10n.text(
            "TRANSFER_OUT bucht vom oben gewählten Konto zum Gegenkonto; TRANSFER_IN in die Gegenrichtung. Bei Fremdwährung gehören Betrag und Währung zum abgebenden Konto, Bruttobetrag und Bruttowährung zum empfangenden Konto."
          )
        )
          .font(.caption).foregroundStyle(.secondary)
      case .portfolio:
        Picker(L10n.text("Empfangendes Depot"), selection: $options.secondaryPortfolio) {
          Text(BookingImportLabels.noPortfolio).tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [options.secondaryPortfolio])) {
            Text(assetStatusLabel(labels.portfolio($0.id), retired: $0.retired)).tag($0.id)
          }
        }
        Text(
          L10n.text(
            "Das oben gewählte Depot gibt die Stücke ab. Das zweite Depot empfängt sie. Wie beim PP-CSV-Import gilt diese Richtung für TRANSFER_IN und TRANSFER_OUT. Ein Konto wird nicht benötigt. Prüfe beide Seiten in der Vorschau."
          )
        )
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func currencyAccountMapping(_ labels: BookingImportLabels, title: String) -> some View {
    let accounts = model.document.accounts
    let base = accounts.first { $0.id == options.account }?.currency
    let alternatives = Dictionary(grouping: accounts.filter { $0.currency != base }, by: \.currency)
    return DisclosureGroup(title) {
      VStack(alignment: .leading, spacing: 7) {
        Text(
          L10n.text(
            "Das Zielkonto gilt für seine Währung. Ordne für weitere Buchungswährungen ein vorhandenes Konto zu."
          )
        ).font(.caption).foregroundStyle(.secondary)
        if alternatives.isEmpty {
          Text(L10n.text("Weitere Konten kannst du unter Konten & Depots anlegen."))
            .font(.caption).foregroundStyle(.secondary)
        } else {
          ForEach(alternatives.keys.sorted(), id: \.self) { currency in
            Picker(
              L10n.text("Konto in %@", currency),
              selection: Binding(
                get: { options.currencyAccounts[currency] ?? "" },
                set: { options.currencyAccounts[currency] = optional($0) })
            ) {
              Text(L10n.text("Bitte wählen")).tag("")
              ForEach(alternatives[currency, default: []]) { target in
                Text(labels.account(target.id)).tag(target.id)
              }
            }.frame(maxWidth: 365, alignment: .leading)
          }
        }
      }.padding(.top, 6)
    }
  }

  private func pickFile() {
    guard hasCurrentProject else { return }
    let kind = options.kind
    let panel = NSOpenPanel()
    panel.allowedContentTypes = kind.formats
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = kind == .pdf
    if panel.runModal() == .OK, hasCurrentProject {
      if kind == .pdf && panel.urls.count > PDFImportLoader.maxFiles {
        urls = []
        error = L10n.text("Wähle höchstens %@ PDF-Dateien pro Import.", String(PDFImportLoader.maxFiles))
      } else {
        urls = panel.urls
        error = nil
      }
    }
  }

  private func analyze() {
    guard hasCurrentProject, !loading, pdfRequest == nil, let url = urls.first else { return }
    let options = self.options
    let kind = options.kind
    let targets = BookingImportTargets(
      accountId: optional(options.account), portfolioId: optional(options.portfolio))
    let context: ImportContext
    let csvTransfers: CSVTransferTargets?
    do {
      context = try targets.context(
        in: model.document,
        currencyAccounts: kind == .flex || kind == .pdf ? options.currencyAccounts : [:],
        pdfTransferAccountId: kind == .pdf ? optional(options.pdfTransferAccount) : nil,
        allowPortfolioOnly: kind == .csv)
      csvTransfers = kind == .csv
        ? try targets.csvTransfers(in: model.document, mode: options.csvTransferMode,
          secondaryAccountId: optional(options.secondaryAccount),
          secondaryPortfolioId: optional(options.secondaryPortfolio)) : nil
    } catch {
      self.error = error.localizedDescription
      return
    }
    let stamp = DocumentStamp(model)
    if kind == .pdf {
      error = nil
      pdfRequest = PDFImportRequest(urls: urls, context: context, document: stamp)
      return
    }
    let mapping =
      kind == .csv
      ? CSVMapping(
        columns: options.columns.mapValues(WorkbenchFormat.trimmed).filter { !$0.value.isEmpty },
        delimiter: options.delimiter.first, decimalSeparator: options.decimal.first,
        transferTargets: csvTransfers,
        accountTarget: model.document.accounts.first { $0.id == options.account },
        portfolioTarget: model.document.portfolios.first { $0.id == options.portfolio })
      : nil
    let format = kind
    let importContext = context
    loading = true
    error = nil
    Task {
      do {
        let source = try await Task.detached {
          try loadBookingImport(url: url, context: importContext, format: format, mapping: mapping)
        }.value
        guard model.databaseReady, DocumentStamp(model) == stamp else {
          throw ViewInputError(
            L10n.text("Das Portfolio wurde während des Einlesens geändert. Erstelle eine neue Vorschau."))
        }
        preview = BookingPreview(
          source: source, document: stamp, duplicates: model.duplicateImportIds(source))
      } catch let failure { error = failure.localizedDescription }
      loading = false
    }
  }

  private var csvPresets: [String: BookingCSVColumnPreset] {
    (try? JSONDecoder().decode([String: BookingCSVColumnPreset].self, from: storedCSVPresets)) ?? [:]
  }

  private var csvPresetControls: some View {
    let presets = csvPresets
    let name = WorkbenchFormat.trimmed(presetName)
    return ViewThatFits(in: .horizontal) {
      HStack { csvPresetActions(presets, name: name) }
      VStack(alignment: .leading) { csvPresetActions(presets, name: name) }
    }
  }

  @ViewBuilder private func csvPresetActions(_ presets: [String: BookingCSVColumnPreset], name: String)
    -> some View
  {
    Menu(L10n.text("CSV-Zuordnung laden")) {
      ForEach(presets.keys.sorted(), id: \.self) { key in
        Button(key) {
          guard let preset = presets[key] else { return }
          options.columns = preset.columns
          options.delimiter = preset.delimiter
          options.decimal = preset.decimal
          presetName = key
        }
      }
    }.disabled(presets.isEmpty)
    TextField(L10n.text("Name der CSV-Zuordnung"), text: $presetName).frame(maxWidth: 210)
    Button(presets[name] == nil ? L10n.text("Zuordnung speichern") : L10n.text("Zuordnung aktualisieren")) {
      var updated = presets
      updated[name] = BookingCSVColumnPreset(
        columns: options.columns.mapValues(WorkbenchFormat.trimmed).filter { !$0.value.isEmpty },
        delimiter: options.delimiter, decimal: options.decimal)
      saveCSVPresets(updated)
    }.disabled(name.isEmpty || name.count > 80 || (presets.count >= 50 && presets[name] == nil))
    Button(L10n.text("Zuordnung löschen"), role: .destructive) {
      var updated = presets
      updated.removeValue(forKey: name)
      saveCSVPresets(updated)
      presetName = ""
    }.disabled(presets[name] == nil)
  }

  private func saveCSVPresets(_ presets: [String: BookingCSVColumnPreset]) {
    do {
      storedCSVPresets = try JSONEncoder().encode(presets)
    } catch {
      self.error = L10n.text("Die CSV-Zuordnung konnte nicht gespeichert werden.")
    }
  }

  private func finishImport() {
    urls = []
    committedOptions = options
  }

  private func analyzePDF(_ request: PDFImportRequest) async {
    let worker = Task.detached(priority: .userInitiated) {
      try PDFImportLoader.load(request.urls, context: request.context)
    }
    do {
      let batch = try await withTaskCancellationHandler {
        try await worker.value
      } onCancel: {
        worker.cancel()
      }
      try Task.checkCancellation()
      guard pdfRequest?.id == request.id else { return }
      guard model.databaseReady, DocumentStamp(model) == request.document else {
        throw ViewInputError(
          L10n.text("Das Portfolio wurde während des Einlesens geändert. Erstelle eine neue Vorschau."))
      }
      let review = PDFImportReview(
        batch, including: Set(batch.files.map(\.id)), findDuplicates: model.duplicateImportIds)
      pdfPreview = PDFImportSheetItem(
        batch: batch, document: request.document, initialReview: review)
    } catch let failure {
      guard !Task.isCancelled, pdfRequest?.id == request.id else { return }
      error = failure.localizedDescription
    }
    if pdfRequest?.id == request.id { pdfRequest = nil }
  }
}

private struct PDFImportRequest: Identifiable, Sendable {
  let id = UUID()
  let urls: [URL]
  let context: ImportContext
  let document: DocumentStamp
}

private struct BookingCSVColumnPreset: Codable {
  let columns: [String: String]
  let delimiter: String
  let decimal: String
}

private func loadBookingImport(
  url: URL, context: ImportContext, format: ImportKind, mapping: CSVMapping?
) throws -> ImportPreview {
  let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
  guard size <= 64 * 1024 * 1024 else { throw ViewInputError(L10n.text("Die Datei ist zu groß.")) }
  if format == .xtb {
    return parseXTBCSV(try Data(contentsOf: url), filename: url.lastPathComponent, context: context)
  }
  if format == .tradeRepublic {
    return parseTradeRepublicCSV(
      try Data(contentsOf: url), filename: url.lastPathComponent, context: context)
  }
  let text = try String(contentsOf: url, encoding: .utf8)
  if let mapping { return parseCSV(text, context: context, mapping: mapping) }
  return parseIBFlexXML(text, context: context)
}

private struct BookingPreviewSheet: View {
  let preview: BookingPreview
  @ObservedObject var model: AppModel
  let onCommit: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var include: Set<String> = []
  @State private var error: String?

  private var count: Int {
    preview.source.transactions.count - preview.duplicates.count + include.count
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(
        L10n.text("Importvorschau"),
        L10n.text(
          "%@ · %@ Buchungen · %@ neue Wertpapiere", preview.source.source,
          String(preview.source.transactions.count), String(preview.source.securities.count))
      )
      if !preview.duplicates.isEmpty {
        Text(
          L10n.text(
            "%@ mögliche Dubletten sind abgewählt. Verknüpfte Buchungen werden gemeinsam ausgewählt.",
            String(preview.duplicates.count))
        ).font(.caption).foregroundStyle(.secondary)
      }
      DataWarnings(title: L10n.text("Importfehler"), messages: preview.source.errors)
      DataWarnings(title: L10n.text("Importhinweise"), messages: preview.source.warnings)
      if let error { Text(error).foregroundStyle(WorkbenchStyle.negative).font(.subheadline) }
      if preview.document != DocumentStamp(model) {
        Label(
          L10n.text("Das Portfolio wurde seit der Vorschau geändert. Erstelle eine neue Vorschau."),
          systemImage: "exclamationmark.circle"
        ).font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
      }
      if !preview.source.transactions.isEmpty { table }
      Divider()
      HStack(spacing: 8) {
        Text(L10n.text("%@ Buchungen zur Übernahme", String(count))).font(.subheadline).foregroundStyle(.secondary)
        Spacer()
        Button(L10n.text("Abbrechen"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Buchungen übernehmen"), action: save).keyboardShortcut(.defaultAction).buttonStyle(
          .borderedProminent
        )
        .disabled(
          count == 0 || !preview.source.errors.isEmpty || preview.document != DocumentStamp(model))
      }
    }.padding(WorkbenchStyle.panelInset).frame(width: 760)
  }

  private var table: some View {
    let labels = BookingImportLabels(model.document, newSecurities: preview.source.securities)
    return Table(preview.source.transactions) {
      TableColumn(L10n.text("Datum")) { row in Text(WorkbenchFormat.dayLabel(row.date)) }.width(min: 75)
      TableColumn(L10n.text("Art")) { row in Text(bookingLabel(row.type)) }.width(min: 77)
      TableColumn(L10n.text("Konto / Depot")) { row in
        let owner = labels.owner(row)
        Text(owner).lineLimit(1).truncationMode(.middle).help(owner)
      }.width(min: 85, ideal: 145)
      TableColumn(L10n.text("Wertpapier")) { row in
        Text(labels.security(row.securityId)).lineLimit(1)
      }.width(min: 100)
      TableColumn(L10n.text("Betrag")) { row in
        Text(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
      }.width(min: 78)
      TableColumn(L10n.text("Übernahme")) { row in
        if preview.duplicates.contains(row.id) {
          Toggle(
            L10n.text("Dublette"),
            isOn: Binding(
              get: { include.contains(row.id) },
              set: { selected in
                let group = Set(
                  preview.source.transactions.filter {
                    $0.id == row.id
                      || (row.crossEntryId != nil && row.crossEntryId == $0.crossEntryId)
                  }.map(\.id))
                if selected {
                  include.formUnion(group.intersection(preview.duplicates))
                } else {
                  include.subtract(group)
                }
              })
          ).toggleStyle(.checkbox)
        } else {
          Text(L10n.text("Neu")).foregroundStyle(WorkbenchStyle.teal)
        }
      }.width(min: 82, ideal: 100)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: tableHeight(preview.source.transactions.count, maxHeight: 290))
  }

  private func save() {
    if model.commitImport(
      preview.source, includingDuplicates: include, expectedRevision: preview.document.revision,
      expectedIdentity: preview.document.identity)
    {
      onCommit()
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
