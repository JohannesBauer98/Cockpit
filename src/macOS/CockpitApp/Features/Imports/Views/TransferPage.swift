import AppSession
import AppContracts
import AppInterface
import AppKit
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

package struct TransferPage: View {
  @ObservedObject package var model: FeatureModel
  @State private var restore = false
  @State private var task = ImportTask.statements

  private enum ImportTask: String, CaseIterable, Identifiable {
    case statements = "Statements & transactions"
    case portfolio = "Portfolio Performance XML"
    case positions = "Positions CSV"
    case securities = "Securities CSV"
    var id: Self { self }
    var title: String {
      switch self {
      case .statements: L10n.text("Statements & transactions")
      case .portfolio: L10n.text("Portfolio Performance XML")
      case .positions: L10n.text("Positions CSV")
      case .securities: L10n.text("Securities CSV")
      }
    }
    var symbol: String {
      switch self {
      case .statements: "doc.text.magnifyingglass"
      case .portfolio: "briefcase"
      case .positions: "chart.bar.doc.horizontal"
      case .securities: "list.bullet.rectangle"
      }
    }
  }
  @State private var restoreStamp: DocumentStamp?

  package var body: some View {
    PageTitle(
      L10n.text("Import & Export"),
      L10n.text("Exchange portfolios, transactions and security data locally."))
    ViewThatFits(in: .horizontal) {
      taskGrid(columns: 4)
      taskGrid(columns: 2)
      taskGrid(columns: 1)
    }
    switch task {
    case .portfolio:
      Panel {
        VStack(alignment: .leading, spacing: 12) {
          ActionLine(
            symbol: "doc.badge.plus", title: L10n.text("Import portfolio"),
            detail: L10n.text(
              "Import securities, accounts, portfolios, transactions and settings from a PP XML file."
            )
          ) {
            Button(L10n.text("Choose XML file …"), action: model.chooseImport)
              .cockpitProminentButtonStyle()
          }
          DataWarnings(title: L10n.text("Import notes"), messages: model.document.warnings)
        }.padding(WorkbenchStyle.panelInset)
      }
    case .statements:
      BookingImportPanel(model: model, kind: .pdf)
    case .positions:
      FinancialContent {
        Panel { PositionCSVImportPanel(model: model).padding(WorkbenchStyle.panelInset) }
      }
    case .securities:
      FinancialContent {
        Panel { SecurityCSVImportPanel(model: model).padding(WorkbenchStyle.panelInset) }
          .id(model.documentIdentity)
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Export data"),
          L10n.text("For Portfolio Performance, spreadsheets or a local backup"))
        ActionLine(
          symbol: "doc.text", title: L10n.text("Portfolio Performance XML"),
          detail: L10n.text("Save the portfolio in the exchange format.")
        ) {
          Button(L10n.text("Export XML …"), action: model.chooseExport)
        }
        Divider()
        ActionLine(
          symbol: "tablecells", title: L10n.text("Transaction journal as CSV"),
          detail: L10n.text("Save transactions for analysis in spreadsheet apps.")
        ) {
          Button(L10n.text("Export CSV …"), action: exportBookings)
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(L10n.text("Backup & recovery"))
        ActionLine(
          symbol: "externaldrive", title: L10n.text("Database backup"),
          detail: L10n.text("Create a SQLite backup of the local portfolio.")
        ) {
          Button(L10n.text("Save backup …"), action: model.chooseBackup)
          Button(L10n.text("Restore …")) {
            restoreStamp = DocumentStamp(model)
            restore = true
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    Color.clear.frame(height: 0).confirmationDialog(
      L10n.text("Restore database backup?"), isPresented: $restore, titleVisibility: .visible
    ) {
      Button(L10n.text("Choose backup"), role: .destructive) {
        if let restoreStamp { model.chooseRestore(expected: restoreStamp) }
      }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: {
      Text(
        L10n.text(
          "The backup replaces the open portfolio data. You can recover the previous version from the change history."
        )
      )
    }
  }

  private func taskGrid(columns: Int) -> some View {
    let gap: CGFloat = 12
    let minimum: CGFloat = 164
    return LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: minimum), spacing: gap),
      count: columns), spacing: gap) {
      ForEach(ImportTask.allCases) { item in
        let selected = task == item
        let shape = RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
        Button { task = item } label: {
          VStack(spacing: 8) {
            Image(systemName: item.symbol).font(.title2)
              .foregroundStyle(WorkbenchStyle.accent)
              .accessibilityHidden(true)
            Text(item.title).font(.headline).multilineTextAlignment(.center)
              .lineLimit(2, reservesSpace: true)
          }
          .padding(12)
          .frame(maxWidth: .infinity, minHeight: 88)
          .background(selected ? WorkbenchStyle.accent.opacity(0.12) : WorkbenchStyle.panel, in: shape)
          .overlay {
            shape.strokeBorder(selected ? WorkbenchStyle.accent : WorkbenchStyle.panelBorder,
              lineWidth: selected ? 2 : 1)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
          .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(item.title)
      }
    }
    .frame(minWidth: CGFloat(columns) * minimum + CGFloat(columns - 1) * gap)
  }

  private func exportBookings() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Buchungen.csv"
    if panel.runModal() == .OK, let url = panel.url {
      do {
        try exportCSV(model.document).write(to: url, atomically: true, encoding: .utf8)
        model.status = L10n.text("Transaction journal exported")
      } catch { model.error = error.localizedDescription }
    }
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}

package struct ContextualBookingImportPage: View {
  @ObservedObject package var model: FeatureModel
  package let launch: BookingImportLaunch
  package let back: () -> Void
  package let openGeneralImport: () -> Void

  package var body: some View {
    Button(action: back) {
      Label(L10n.text("Back to account or portfolio"), systemImage: "chevron.left")
    }.buttonStyle(.borderless)
    PageTitle(
      title: L10n.text("Import transactions"),
      subtitle: L10n.text(
        "Review the preselected destinations and confirm the transactions in the preview.")
    ) {
      Button(L10n.text("All import options"), action: openGeneralImport)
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
        title: L10n.text("Import destination unavailable"),
        messages: [L10n.text("Open an existing cash or portfolio and start the import again.")])
    }
  }

  package init(
    model: FeatureModel, launch: BookingImportLaunch, back: @escaping () -> Void,
    openGeneralImport: @escaping () -> Void
  ) {
    self.model = model
    self.launch = launch
    self.back = back
    self.openGeneralImport = openGeneralImport
  }
}

package enum ImportKind: String, CaseIterable, Identifiable, Sendable {
  case csv = "CSV-Buchungen"
  case xtb = "XTB Cash Operations (CSV)"
  case tradeRepublic = "Trade Republic (CSV)"
  case pdf = "Wertpapierabrechnungen (PDF)"
  case flex = "Interactive Brokers Flex XML"
  package var id: Self { self }
  package var title: String { L10n.legacyText(rawValue) }
  package var formats: [UTType] {
    switch self {
    case .csv, .xtb, .tradeRepublic: [.commaSeparatedText, .tabSeparatedText]
    case .pdf: [.pdf]
    case .flex: [.xml]
    }
  }
  package var detail: String {
    switch self {
    case .csv:
      L10n.text(
        "CSV with column headers for date, type and amount. You can map other column names."
      )
    case .tradeRepublic:
      L10n.text("Trade Republic transaction export with date, category, type, amount and currency.")
    case .xtb:
      L10n.text(
        "XTB Cash Operations export. The filename starts with the account currency, for example EUR_Konto.csv."
      )
    case .flex: L10n.text("Export from a Flex Query with trades and cash transactions.")
    case .pdf:
      L10n.text(
        "Trade Republic support covers verified purchases, sales, savings plans, dividends, interest and advance lump-sum taxes. Other supported institutions include Baader Bank, Scalable Capital, ING, DKB, comdirect, Consorsbank, S Broker/Sparkasse, Commerzbank, Postbank, Flatex / FinTech Group Bank, N26, Deutsche Bank, DAB, Onvista, DEGIRO, C24, Alpac Capital, Bank11, Bundesschatz, Raisin Bank, Ford Money, Openbank, Tradegate, VW Bank, Upvest and Robinhood. Support covers verified statement variants. Review shares, fees, taxes and foreign currencies in the transaction details before importing."
      )
    }
  }
}

package struct BookingPreview: Identifiable {
  package let id = UUID()
  package let source: ImportPreview
  package let document: DocumentStamp
  package let duplicates: Set<String>

  package init(source: ImportPreview, document: DocumentStamp, duplicates: Set<String>) {
    self.source = source
    self.document = document
    self.duplicates = duplicates
  }
}

package struct BookingImportOptions: Equatable {
  package var kind: ImportKind
  package var account: String
  package var portfolio: String
  package var currencyAccounts: [String: String] = [:]
  package var csvTransferMode: BookingCSVTransferMode = .none
  package var csvNamedDestinations = false
  package var flexCashDestinations: [String: [String: String]] = [:]
  package var flexPortfolioDestinations: [String: String] = [:]
  package var secondaryAccount = ""
  package var pdfTransferAccount = ""
  package var secondaryPortfolio = ""
  package var columns: [String: String] = [:]
  package var delimiter = ""
  package var decimal = ""

  package init(
    kind: ImportKind, account: String, portfolio: String,
    currencyAccounts: [String: String] = [:], csvTransferMode: BookingCSVTransferMode = .none,
    csvNamedDestinations: Bool = false, flexCashDestinations: [String: [String: String]] = [:],
    flexPortfolioDestinations: [String: String] = [:], secondaryAccount: String = "",
    pdfTransferAccount: String = "", secondaryPortfolio: String = "",
    columns: [String: String] = [:], delimiter: String = "", decimal: String = ""
  ) {
    self.kind = kind
    self.account = account
    self.portfolio = portfolio
    self.currencyAccounts = currencyAccounts
    self.csvTransferMode = csvTransferMode
    self.csvNamedDestinations = csvNamedDestinations
    self.flexCashDestinations = flexCashDestinations
    self.flexPortfolioDestinations = flexPortfolioDestinations
    self.secondaryAccount = secondaryAccount
    self.pdfTransferAccount = pdfTransferAccount
    self.secondaryPortfolio = secondaryPortfolio
    self.columns = columns
    self.delimiter = delimiter
    self.decimal = decimal
  }
}

package struct BookingImportPanel: View {
  @Environment(\.guidanceInteraction) private var guidanceInteraction
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  private let initialTargets: BookingImportTargets?
  private let project: UUID
  private let close: (() -> Void)?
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
    project: UUID? = nil, close: (() -> Void)? = nil
  ) {
    self.model = model
    self.initialTargets = initialTargets
    self.project = project ?? model.documentIdentity
    self.close = close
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

  private var canConfigureImport: Bool {
    !model.document.accounts.isEmpty || (options.kind == .csv && !model.document.portfolios.isEmpty)
  }

  package var body: some View {
    let request = pdfRequest
    Group {
      if close != nil {
        VStack(alignment: .leading, spacing: 0) {
          importTitle.padding(WorkbenchStyle.panelInset)
          Divider()
          ScrollView {
            importChoices.padding(WorkbenchStyle.panelInset)
              .frame(maxWidth: .infinity, alignment: .leading)
          }.frame(minHeight: 200, idealHeight: 350, maxHeight: 450)
          Divider()
          importActions.padding(WorkbenchStyle.panelInset)
        }
        .frame(width: 720)
        .background(WorkbenchStyle.panel)
      } else {
        Panel {
          VStack(alignment: .leading, spacing: 14) {
            importTitle
            importChoices
            if canConfigureImport && !hidesFinancialValues {
              Divider()
              importActions
            }
          }
          .padding(WorkbenchStyle.panelInset)
        }
      }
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

  private var importTitle: some View {
    PanelTitle(
      L10n.text("Import transactions"),
      L10n.text("PDF statements, transaction CSVs and Flex reports"))
  }

  private var importChoices: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker(L10n.text("File format"), selection: $options.kind) {
        ForEach(initialTargets == nil ? ImportKind.allCases : [.csv, .pdf]) {
          Text($0.title).tag($0)
        }
      }
      .frame(maxWidth: 330)
      .disabled(loading || pdfRequest != nil)
      .guidanceTarget("imports")
      if canConfigureImport {
        FinancialContent { importForm }
      } else {
        ActionLine(
          symbol: "building.columns", title: L10n.text("Create a destination account"),
          detail: L10n.text("Import requires an account in the transaction currency.")
        ) {
          Button(L10n.text("Go to Accounts & Portfolios")) {
            close?()
            model.selection = .accounts
          }
        }
      }
    }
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
    }
  }

  private var importActions: some View {
    HStack {
      if canConfigureImport && !hidesFinancialValues {
        if loading || pdfRequest != nil { ProgressView().controlSize(.small) }
        if let request = pdfRequest {
          Text(L10n.text("Reviewing %@ PDF files …", String(request.urls.count)))
            .font(.caption).foregroundStyle(.secondary)
          if close == nil { Button(L10n.text("Cancel")) { pdfRequest = nil } }
        }
        if let error {
          Label(error, systemImage: "exclamationmark.circle")
            .foregroundStyle(WorkbenchStyle.negative).font(.subheadline)
        }
      }
      Spacer()
      if let close {
        Button(L10n.text("Cancel"), role: .cancel, action: close).keyboardShortcut(.cancelAction)
      }
      if canConfigureImport && !hidesFinancialValues {
        Button(action: analyze) {
          Label(L10n.text("Create import preview"), systemImage: "doc.text.magnifyingglass")
        }
        .cockpitProminentButtonStyle()
        .disabled(
          !hasCurrentProject || urls.isEmpty
            || (!usesCSVNamedDestinations && !usesFlexDestinations && options.account.isEmpty
              && !(options.kind == .csv && !options.portfolio.isEmpty))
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

package struct PDFImportRequest: Identifiable, Sendable {
  package let id = UUID()
  package let urls: [URL]
  package let context: ImportContext
  package let document: DocumentStamp

  package init(urls: [URL], context: ImportContext, document: DocumentStamp) {
    self.urls = urls
    self.context = context
    self.document = document
  }
}

package func checkBookingImportSize(_ url: URL) throws {
  let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
  guard size <= 64 * 1024 * 1024 else { throw ViewInputError(L10n.text("The file is too large.")) }
}

package func readBookingImportText(_ url: URL) throws -> String {
  try checkBookingImportSize(url)
  return try String(contentsOf: url, encoding: .utf8)
}

package func loadBookingImport(
  url: URL, context: ImportContext, format: ImportKind, mapping: CSVMapping?,
  flexDestinations: [String: IBFlexStatementDestination]
) throws -> ImportPreview {
  try checkBookingImportSize(url)
  if format == .xtb {
    return parseXTBCSV(try Data(contentsOf: url), filename: url.lastPathComponent, context: context)
  }
  if format == .tradeRepublic {
    return parseTradeRepublicCSV(
      try Data(contentsOf: url), filename: url.lastPathComponent, context: context)
  }
  let text = try String(contentsOf: url, encoding: .utf8)
  if let mapping { return parseCSV(text, context: context, mapping: mapping) }
  return parseIBFlexXML(text, context: context, statementDestinations: flexDestinations)
}

package struct BookingPreviewSheet: View {
  package let preview: BookingPreview
  @ObservedObject package var model: FeatureModel
  package let onCommit: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var include: Set<String> = []
  @State private var error: String?
  @State private var committing = false

  private var count: Int {
    preview.source.transactions.count - preview.duplicates.count + include.count
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(
        L10n.text("Import preview"),
        L10n.text(
          "%@ · %@ transactions · %@ new securities", preview.source.source,
          String(preview.source.transactions.count), String(preview.source.securities.count))
      )
      if !preview.duplicates.isEmpty {
        Text(
          L10n.text(
            "%@ potential duplicates are deselected. Linked transactions are selected together.",
            String(preview.duplicates.count))
        ).font(.caption).foregroundStyle(.secondary)
      }
      DataWarnings(title: L10n.text("Import errors"), messages: preview.source.errors)
      DataWarnings(title: L10n.text("Import notes"), messages: preview.source.warnings)
      if let error { Text(error).foregroundStyle(WorkbenchStyle.negative).font(.subheadline) }
      if preview.document != DocumentStamp(model) {
        Label(
          L10n.text("The portfolio has changed since the preview. Create a new preview."),
          systemImage: "exclamationmark.circle"
        ).font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
      }
      if !preview.source.transactions.isEmpty { table }
      Divider()
      HStack(spacing: 8) {
        Text(L10n.text("%@ transactions to import", String(count))).font(.subheadline)
          .foregroundStyle(.secondary)
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Import transactions", key: "import.applyTransactions")) { Task { await save() } }
          .disabled(committing)
          .keyboardShortcut(.defaultAction).buttonStyle(
            .borderedProminent
          )
          .disabled(
            count == 0 || !preview.source.errors.isEmpty || preview.document != DocumentStamp(model)
          )
      }
    }.padding(WorkbenchStyle.panelInset).frame(width: 760)
  }

  private var table: some View {
    let labels = BookingImportLabels(model.document, newSecurities: preview.source.securities)
    return SortableTable(preview.source.transactions) { sort in
      TableColumn(L10n.text("Date"), sortUsing: sort.text("date", { $0.date })) { row in
        Text(WorkbenchFormat.dayLabel(row.date))
      }.width(min: 75)
      TableColumn(L10n.text("Type"), sortUsing: sort.text("type", { bookingLabel($0.type) })) {
        row in Text(bookingLabel(row.type))
      }.width(min: 77)
      TableColumn(
        L10n.text("Account / Portfolio"), sortUsing: sort.text("owner", { labels.owner($0) })
      ) { row in
        let owner = labels.owner(row)
        Text(owner).lineLimit(1).truncationMode(.middle).help(owner)
      }.width(min: 85, ideal: 145)
      TableColumn(
        L10n.text("Security"), sortUsing: sort.text("security", { labels.security($0.securityId) })
      ) { row in
        Text(labels.security(row.securityId)).lineLimit(1)
      }.width(min: 100)
      TableColumn(L10n.text("Amount"), sortUsing: sort.decimal("amount", { $0.amount })) { row in
        Text(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
      }.width(min: 78)
      TableColumn(
        L10n.text("Import"),
        sortUsing: sort.text(
          "import",
          { preview.duplicates.contains($0.id) ? L10n.text("Duplicate") : L10n.text("New") })
      ) { row in
        if preview.duplicates.contains(row.id) {
          Toggle(
            L10n.text("Duplicate"),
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
          Text(L10n.text("New")).foregroundStyle(WorkbenchStyle.teal)
        }
      }.width(min: 82, ideal: 100)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: tableHeight(preview.source.transactions.count, maxHeight: 290))
  }

  private func save() async {
    guard !committing else { return }
    committing = true
    defer { committing = false }
    if await model.commitImportInBackground(preview.source, includingDuplicates: include, expected: preview.document)
    {
      onCommit()
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  package init(
    preview: BookingPreview, model: FeatureModel, onCommit: @escaping () -> Void
  ) {
    self.preview = preview
    self.model = model
    self.onCommit = onCommit
  }
}
