import AppSession
import AppContracts
import AppInterface
import AppKit
import DesktopComponents
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

package struct BookingImportPanel: View {
  @Environment(\.guidanceInteraction) private var guidanceInteraction
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  private let initialTargets: BookingImportTargets?
  private let project: UUID
  @AppStorage("bookingCSVPresetsV1") private var storedCSVPresets = Data()
  @State private var presetName = ""
  @State private var options: BookingImportOptions
  @State private var committedOptions: BookingImportOptions
  @State private var urls: [URL] = []
  @State private var flexSources: [IBFlexSourceAccount] = []
  @State private var loading = false
  @State private var error: String?
  @State private var preview: BookingPreview?
  @State private var pdfRequest: PDFImportRequest?
  @State private var pdfPreview: PDFImportSheetItem?

  package init(
    model: FeatureModel, kind: ImportKind = .csv,
    initialTargets: BookingImportTargets? = nil,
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

  private var usesCSVNamedDestinations: Bool {
    initialTargets == nil && options.kind == .csv && options.csvNamedDestinations
  }

  private var usesFlexDestinations: Bool { options.kind == .flex && !flexSources.isEmpty }

  package var body: some View {
    let request = pdfRequest
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        PanelTitle(
          L10n.text("Import transactions"),
          L10n.text("PDF statements, transaction CSVs and Flex reports"))
        HStack {
          Picker(L10n.text("File format"), selection: $options.kind) {
            ForEach(initialTargets == nil ? ImportKind.allCases : [.csv, .pdf]) {
              Text($0.title).tag($0)
            }
          }
          .frame(maxWidth: 330)
          .disabled(loading || pdfRequest != nil)
          .guidanceTarget("imports")
          Spacer(minLength: 0)
        }
        if model.document.accounts.isEmpty
          && !(options.kind == .csv && !model.document.portfolios.isEmpty)
        {
          ActionLine(
            symbol: "building.columns", title: L10n.text("Create a destination account"),
            detail: L10n.text("Import requires an account in the transaction currency.")
          ) {
            Button(L10n.text("Go to Accounts & Portfolios")) { model.selection = .accounts }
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
      guidanceInteraction("imports")
      options.pdfTransferAccount = ""
      urls = []
      flexSources = []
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
            kind == .pdf
              ? L10n.text("Choose PDF files …")
              : L10n.text("Choose file …", key: "import.selectFile"),
            systemImage: "folder")
        }
        if let first = urls.first {
          Text(
            urls.count == 1
              ? first.lastPathComponent : L10n.text("%@ PDF files", String(urls.count))
          )
          .font(.subheadline).lineLimit(1)
          .help(urls.map(\.lastPathComponent).joined(separator: "\n"))
        } else {
          Text(L10n.text("No file selected")).font(.subheadline).foregroundStyle(.secondary)
        }
      }
      .disabled(loading || pdfRequest != nil)
      if kind == .pdf {
        DisclosureGroup(L10n.text("Supported statements")) {
          Text(kind.detail).font(.caption).foregroundStyle(.secondary).padding(.top, 5)
        }
        TradeRepublicCorrectionAction(model: model, accountId: options.account)
          .disabled(loading || pdfRequest != nil)
      } else {
        Text(kind.detail).font(.caption).foregroundStyle(.secondary)
      }
      Divider()
      if kind == .csv && initialTargets == nil {
        Toggle(
          L10n.text("Use account and portfolio names from each CSV row"),
          isOn: $options.csvNamedDestinations
        )
        .disabled(loading)
      }
      if usesFlexDestinations {
        flexDestinationPickers(labels).disabled(loading)
      } else if usesCSVNamedDestinations {
        Text(
          L10n.text(
            "Name each destination in its own CSV column. For transfers, also name the counterpart. Verify the resolved destinations in the preview."
          )
        )
        .font(.caption).foregroundStyle(.secondary)
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 16) { targetPickers(labels) }
          VStack(alignment: .leading, spacing: 8) { targetPickers(labels) }
        }.disabled(loading || pdfRequest != nil)
      }
      if let initialTargets, initialTargets.portfolioId == options.portfolio,
        initialTargets.accountId == nil,
        options.account.isEmpty
      {
        Text(
          kind == .csv
            ? L10n.text(
              "Deliveries and portfolio transfers can be imported without a cash account. Purchases, sales and cash transactions require a destination account."
            )
            : L10n.text(
              "This portfolio has no available reference account. Choose a destination account.")
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      if kind == .pdf,
        let primary = model.document.accounts.first(where: { $0.id == options.account })
      {
        let candidates = model.document.accounts.filter {
          $0.id != primary.id && $0.currency == primary.currency && $0.retired != true
        }
        if !candidates.isEmpty {
          DisclosureGroup(L10n.text("Additional accounts from PDFs")) {
            Picker(L10n.text("Counter Account"), selection: $options.pdfTransferAccount) {
              Text(L10n.text("No counterpart account selected")).tag("")
              ForEach(candidates) { Text(labels.account($0.id)).tag($0.id) }
            }
            Text(
              L10n.text(
                "For transfers and separate tax refunds, select the other account in the same currency. Review each destination in the preview."
              )
            )
            .font(.caption).foregroundStyle(.secondary)
          }.disabled(loading || pdfRequest != nil)
        }
      }
      if (kind == .flex && !usesFlexDestinations) || kind == .pdf {
        currencyAccountMapping(
          labels,
          title: kind == .flex
            ? L10n.text("IB accounts by transaction currency")
            : L10n.text("PDF accounts by transaction currency")
        )
        .disabled(loading || pdfRequest != nil)
      }
      if kind == .csv {
        if !usesCSVNamedDestinations {
          csvTransferOptions(labels).disabled(loading || pdfRequest != nil)
        }
        DisclosureGroup(L10n.text("CSV columns and separators")) {
          Text(L10n.text("Empty fields use the displayed default column headers.")).font(.caption)
            .foregroundStyle(.secondary)
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 7)], spacing: 6) {
            ForEach(csvColumns, id: \.0) { key, title in
              TextField(
                title,
                text: Binding(
                  get: { options.columns[key] ?? "" },
                  set: { options.columns[key] = $0.isEmpty ? nil : $0 }))
            }
          }.padding(.vertical, 5)
          Text(
            L10n.text(
              "With a gross amount and currency, the rate converts to the transaction currency. The importer can derive an exact rate from the two amounts when there are no fees or taxes. A standalone rate converts from the transaction currency to a known security currency. Deliveries and portfolio transfers can be imported without a cash account."
            )
          ).font(.caption).foregroundStyle(.secondary)
          HStack {
            Picker(L10n.text("Column separator"), selection: $options.delimiter) {
              Text(L10n.text("Automatic")).tag("")
              Text(L10n.text("Semicolon")).tag(";")
              Text(L10n.text("Comma")).tag(",")
              Text(L10n.text("Tab")).tag("\t")
            }
            Picker(L10n.text("Decimal separator"), selection: $options.decimal) {
              Text(L10n.text("Automatic")).tag("")
              Text(L10n.text("Comma")).tag(",")
              Text(L10n.text("Dot")).tag(".")
            }
          }
          csvPresetControls
        }.disabled(loading)
      }
      Divider()
      HStack {
        if loading || pdfRequest != nil { ProgressView().controlSize(.small) }
        if let request = pdfRequest {
          Text(L10n.text("Reviewing %@ PDF files …", String(request.urls.count)))
            .font(.caption).foregroundStyle(.secondary)
          Button(L10n.text("Cancel")) { pdfRequest = nil }
        }
        if let error {
          Label(error, systemImage: "exclamationmark.circle")
            .foregroundStyle(WorkbenchStyle.negative).font(.subheadline)
        }
        Spacer()
        Button(action: analyze) {
          Label(L10n.text("Create import preview"), systemImage: "doc.text.magnifyingglass")
        }
        .buttonStyle(.borderedProminent)
        .disabled(
          urls.isEmpty
            || (!usesCSVNamedDestinations && !usesFlexDestinations && options.account.isEmpty
              && !(kind == .csv && !options.portfolio.isEmpty))
            || loading || pdfRequest != nil)
      }
    }
  }

  @ViewBuilder private func targetPickers(_ labels: BookingImportLabels) -> some View {
    Picker(L10n.text("Destination Account"), selection: $options.account) {
      Text(
        options.kind == .csv
          ? L10n.text("No cash account · securities transactions only") : L10n.text("Please select")
      ).tag("")
      ForEach(model.document.accounts) { Text(labels.account($0.id)).tag($0.id) }
    }
    Picker(L10n.text("Destination Portfolio"), selection: $options.portfolio) {
      Text(BookingImportLabels.noPortfolio).tag("")
      ForEach(visibility.portfolios(in: model.document, retaining: [options.portfolio])) {
        Text(assetStatusLabel(labels.portfolio($0.id), retired: $0.retired)).tag($0.id)
      }
    }
  }

  private func flexDestinationPickers(_ labels: BookingImportLabels) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(L10n.text("Choose separate destinations for every account in the Flex report."))
        .font(.caption).foregroundStyle(.secondary)
      ForEach(flexSources) { source in
        Text(L10n.text("Source account %@", source.id)).font(.subheadline.bold())
        ForEach(source.currencies, id: \.self) { currency in
          Picker(
            L10n.text("Account in %@", currency),
            selection: Binding(
              get: { options.flexCashDestinations[source.id]?[currency] ?? "" },
              set: {
                options.flexCashDestinations[source.id, default: [:]][currency] = optional($0)
              })
          ) {
            Text(L10n.text("Please select")).tag("")
            ForEach(
              model.document.accounts.filter { $0.retired != true && $0.currency == currency }
            ) { target in
              Text(labels.account(target.id)).tag(target.id)
            }
          }.frame(maxWidth: 365, alignment: .leading)
        }
        Picker(
          L10n.text("Destination Portfolio"),
          selection: Binding(
            get: { options.flexPortfolioDestinations[source.id] ?? "" },
            set: { options.flexPortfolioDestinations[source.id] = optional($0) })
        ) {
          Text(BookingImportLabels.noPortfolio).tag("")
          ForEach(model.document.portfolios.filter { $0.retired != true }) { target in
            Text(labels.portfolio(target.id)).tag(target.id)
          }
        }.frame(maxWidth: 365, alignment: .leading)
      }
    }
  }

  private func csvTransferOptions(_ labels: BookingImportLabels) -> some View {
    DisclosureGroup(L10n.text("Transfers from CSV")) {
      Picker(L10n.text("Transfer type"), selection: $options.csvTransferMode) {
        ForEach(BookingCSVTransferMode.allCases) { Text($0.title).tag($0) }
      }
      switch options.csvTransferMode {
      case .none:
        Text(
          L10n.text(
            "For account or portfolio transfers, select the transfer type and second account here.")
        )
        .font(.caption).foregroundStyle(.secondary)
      case .account:
        Picker(L10n.text("Counter Account"), selection: $options.secondaryAccount) {
          Text(L10n.text("Please select")).tag("")
          ForEach(model.document.accounts) { Text(labels.account($0.id)).tag($0.id) }
        }
        Text(
          L10n.text(
            "TRANSFER_OUT moves funds from the selected account to the offset account. TRANSFER_IN moves funds in the opposite direction. For currency conversions, the amount and currency belong to the sending account. The gross amount and gross currency belong to the receiving account."
          )
        )
        .font(.caption).foregroundStyle(.secondary)
      case .portfolio:
        Picker(L10n.text("Receiving portfolio"), selection: $options.secondaryPortfolio) {
          Text(BookingImportLabels.noPortfolio).tag("")
          ForEach(
            visibility.portfolios(in: model.document, retaining: [options.secondaryPortfolio])
          ) {
            Text(assetStatusLabel(labels.portfolio($0.id), retired: $0.retired)).tag($0.id)
          }
        }
        Text(
          L10n.text(
            "The portfolio selected above sends the shares to the second account. As with PP’s CSV import, this direction applies to both TRANSFER_IN and TRANSFER_OUT. You can leave the cash account blank. Review both sides in the preview."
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
            "The destination account applies to its own currency. Assign an existing account to each additional transaction currency."
          )
        ).font(.caption).foregroundStyle(.secondary)
        if alternatives.isEmpty {
          Text(L10n.text("You can create more accounts under Accounts & Portfolios."))
            .font(.caption).foregroundStyle(.secondary)
        } else {
          ForEach(alternatives.keys.sorted(), id: \.self) { currency in
            Picker(
              L10n.text("Account in %@", currency),
              selection: Binding(
                get: { options.currencyAccounts[currency] ?? "" },
                set: { options.currencyAccounts[currency] = optional($0) })
            ) {
              Text(L10n.text("Please select")).tag("")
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
        error = L10n.text(
          "Choose at most %@ PDF files per import.", String(PDFImportLoader.maxFiles))
      } else {
        urls = panel.urls
        error = nil
        if kind == .flex, let url = urls.first { inspectFlexFile(url) }
      }
    }
  }

  private func inspectFlexFile(_ url: URL) {
    flexSources = []
    options.flexCashDestinations = [:]
    options.flexPortfolioDestinations = [:]
    loading = true
    Task {
      defer { loading = false }
      do {
        let sources = try await Task.detached {
          try inspectIBFlexSourceAccounts(readBookingImportText(url))
        }.value
        guard hasCurrentProject, options.kind == .flex, urls.first == url else { return }
        flexSources = sources
      } catch let failure {
        guard hasCurrentProject, options.kind == .flex, urls.first == url else { return }
        error = failure.localizedDescription
        urls = []
      }
    }
  }

  private func analyze() {
    guard hasCurrentProject, !loading, pdfRequest == nil, let url = urls.first else { return }
    let options = self.options
    let kind = options.kind
    let document = model.document
    let namedTargets =
      usesCSVNamedDestinations
      ? CSVNamedTargets(accounts: document.accounts, portfolios: document.portfolios) : nil
    let flexDestinations: [String: IBFlexStatementDestination] =
      usesFlexDestinations
      ? Dictionary(
        uniqueKeysWithValues: flexSources.map { source in
          let accounts = source.currencies.compactMap { currency in
            document.accounts.first { $0.id == options.flexCashDestinations[source.id]?[currency] }
              .map { (currency, $0) }
          }
          let portfolio = document.portfolios.first {
            $0.id == options.flexPortfolioDestinations[source.id]
          }
          return (
            source.id,
            IBFlexStatementDestination(
              accounts: Dictionary(uniqueKeysWithValues: accounts), portfolio: portfolio)
          )
        }) : [:]
    let targets = BookingImportTargets(
      accountId: optional(options.account), portfolioId: optional(options.portfolio))
    let context: ImportContext
    let csvTransfers: CSVTransferTargets?
    do {
      if namedTargets != nil || !flexDestinations.isEmpty {
        context = ImportContext(
          accountId: "", baseCurrency: document.baseCurrency,
          existingSecurities: document.securities)
        csvTransfers = nil
      } else {
        context = try targets.context(
          in: document,
          currencyAccounts: kind == .flex || kind == .pdf ? options.currencyAccounts : [:],
          pdfTransferAccountId: kind == .pdf ? optional(options.pdfTransferAccount) : nil,
          allowPortfolioOnly: kind == .csv)
        csvTransfers =
          kind == .csv
          ? try targets.csvTransfers(
            in: document, mode: options.csvTransferMode,
            secondaryAccountId: optional(options.secondaryAccount),
            secondaryPortfolioId: optional(options.secondaryPortfolio)) : nil
      }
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
        accountTarget: document.accounts.first { $0.id == options.account },
        portfolioTarget: document.portfolios.first { $0.id == options.portfolio },
        namedTargets: namedTargets)
      : nil
    let format = kind
    let importContext = context
    loading = true
    error = nil
    Task {
      do {
        let source = try await Task.detached {
          try loadBookingImport(
            url: url, context: importContext, format: format, mapping: mapping,
            flexDestinations: flexDestinations)
        }.value
        guard model.databaseReady, DocumentStamp(model) == stamp else {
          throw ViewInputError(
            L10n.text("The portfolio changed while the file was being read. Create a new preview."))
        }
        preview = BookingPreview(
          source: source, document: stamp, duplicates: model.duplicateImportIds(source))
      } catch let failure { error = failure.localizedDescription }
      loading = false
    }
  }

  private var csvPresets: [String: BookingCSVColumnPreset] {
    (try? JSONDecoder().decode(
      [String: BookingCSVColumnPreset].self, from: storedCSVPresets)) ?? [:]
  }

  private var csvPresetControls: some View {
    let presets = csvPresets
    let name = WorkbenchFormat.trimmed(presetName)
    return ViewThatFits(in: .horizontal) {
      HStack { csvPresetActions(presets, name: name) }
      VStack(alignment: .leading) { csvPresetActions(presets, name: name) }
    }
  }

  @ViewBuilder private func csvPresetActions(
    _ presets: [String: BookingCSVColumnPreset], name: String
  )
    -> some View
  {
    Menu(L10n.text("Load CSV mapping")) {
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
    TextField(L10n.text("CSV mapping name"), text: $presetName).frame(maxWidth: 210)
    Button(presets[name] == nil ? L10n.text("Save mapping") : L10n.text("Update mapping")) {
      var updated = presets
      updated[name] = BookingCSVColumnPreset(
        columns: options.columns.mapValues(WorkbenchFormat.trimmed).filter { !$0.value.isEmpty },
        delimiter: options.delimiter, decimal: options.decimal)
      saveCSVPresets(updated)
    }.disabled(name.isEmpty || name.count > 80 || (presets.count >= 50 && presets[name] == nil))
    Button(L10n.text("Delete mapping"), role: .destructive) {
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
      self.error = L10n.text("The CSV mapping could not be saved.")
    }
  }

  private func finishImport() {
    urls = []
    flexSources = []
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
          L10n.text("The portfolio changed while the file was being read. Create a new preview."))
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
