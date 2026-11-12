import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneDocuments: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  let openBackup: () -> Void
  let linkFile: () -> Void
  let locateBackup: (RecentPortfolio) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(L10n.text("Your portfolios, on this iPhone")).font(.title.weight(.bold))
      Text(L10n.text("Create a portfolio or bring an exported Cockpit backup from your Mac."))
        .font(.subheadline).foregroundStyle(.secondary)
    }
    .padding(.bottom, 8)
    if !model.session.recentPortfolios.isEmpty {
      PhoneSection(L10n.text("Recent portfolios")) {
        PhoneCard {
          ForEach(model.session.recentPortfolios) { entry in
            HStack(spacing: 0) {
              Button {
                if entry.isAvailable { model.openRecent(entry) } else { locateBackup(entry) }
              } label: {
                PhoneRow(title: entry.name,
                  detail: entry.linkedBookmark != nil ? L10n.text("Linked file")
                    : entry.isAvailable ? L10n.text("Stored on this iPhone") : L10n.text("File unavailable"),
                  symbol: "folder", next: true)
              }.buttonStyle(.plain).accessibilityIdentifier("phone.portfolio.recent")
              Menu {
                Button(L10n.text("Locate File …")) { locateBackup(entry) }
                Button(L10n.text("Remove from List")) { model.session.removeRecentPortfolio(entry) }
              } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                  .accessibilityLabel(L10n.text("More actions for %@", entry.name))
              }.accessibilityIdentifier("phone.portfolio.recent-actions")
            }
            Divider().padding(.leading, 54)
          }
        }
      }
    }
    PhoneAction(title: L10n.text("New portfolio"), symbol: "plus") { push(.create) }
    VStack(alignment: .leading, spacing: 6) {
      PhoneAction(title: L10n.text("Open linked portfolio"), symbol: "icloud", prominent: false, action: linkFile)
        .accessibilityIdentifier("phone.portfolio.link")
      Text(L10n.text("Changes are saved to the selected file in Files."))
        .font(.footnote).foregroundStyle(.secondary)
    }
    VStack(alignment: .leading, spacing: 6) {
      PhoneAction(title: L10n.text("Open a backup"), symbol: "externaldrive", prominent: false, action: openBackup)
      Text(L10n.text("Choose Browse in Files to find backups in iCloud Drive or On My iPhone."))
        .font(.footnote).foregroundStyle(.secondary)
    }
    if model.isReady {
      PhoneAction(title: L10n.text("Close Portfolio File"), symbol: "xmark.circle", prominent: false) {
        model.session.closeDatabase()
      }.accessibilityIdentifier("phone.portfolio.close")
    }
    if model.sampleURL != nil {
      PhoneAction(title: L10n.text("Open example portfolio"), symbol: "sparkles", prominent: false) {
        model.loadSample()
      }.accessibilityIdentifier("phone.portfolio.example")
    }
    PhoneAction(title: L10n.text("Get started"), symbol: "questionmark.circle", prominent: false) {
      push(.onboarding)
    }
  }
}

struct PhonePortfolioLoading: View {
  @Environment(\.colorScheme) private var scheme
  let title: String

  var body: some View {
    VStack(spacing: 14) {
      ProgressView().controlSize(.large).accessibilityHidden(true)
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      Text(L10n.text("Cockpit is reading the file.")).font(.subheadline).foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(PhoneTheme.canvas(scheme).ignoresSafeArea())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("phone.portfolio.loading")
  }
}

private struct PhoneLanguagePreference: View {
  @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.defaultLanguage.rawValue

  var body: some View {
    let selected = AppLanguage(rawValue: language) ?? AppLanguage.defaultLanguage
    Menu {
      Picker(L10n.text("Language"), selection: $language) {
        ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
      }
      Text(L10n.text("Language changes apply the next time you launch Cockpit."))
    } label: {
      PhoneRow(title: L10n.text("Language"), symbol: "globe", value: selected.title, sensitive: false, next: true)
    }.accessibilityLabel(L10n.text("Language")).accessibilityValue(selected.title)
      .accessibilityIdentifier("phone.settings.language")
  }
}

struct PhoneCreate: View {
  @EnvironmentObject private var model: PhoneModel
  let close: () -> Void
  @State private var name = ""
  var body: some View {
    PhoneCard {
      PhoneField(label: L10n.text("Portfolio name"), value: $name).padding(14)
    }
    PhoneAction(title: L10n.text("Create portfolio"), symbol: "plus") {
      model.create(name)
    }.disabled(WorkbenchFormat.trimmed(name).isEmpty)
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
  }
}

struct PhoneTransfer: View {
  @EnvironmentObject private var model: PhoneModel
  let exportedFilename: String?
  let choose: (PhoneImportKind) -> Void
  let restore: () -> Void
  let export: (PhoneExportKind) -> Void

  var body: some View {
    PhoneSection(L10n.text("Bring in data")) {
      PhoneCard {
        ForEach(PhoneImportKind.allCases) { kind in
          Button { choose(kind) } label: {
            PhoneRow(title: kind.title, detail: subtitle(kind), symbol: kind.symbol, next: true)
          }.buttonStyle(.plain).disabled(model.analyzing)
            .accessibilityIdentifier("phone.import.\(kind.rawValue)")
          if kind != PhoneImportKind.allCases.last { Divider().padding(.leading, 54) }
        }
      }
    }
    PhoneSection(L10n.text("Restore database backup")) {
      PhoneCard {
        Button(action: restore) {
          PhoneRow(title: L10n.text("Restore current portfolio"),
            detail: L10n.text("Review a backup before replacing the open portfolio."),
            symbol: "arrow.counterclockwise", next: true)
        }.buttonStyle(.plain).disabled(model.analyzing).accessibilityIdentifier("phone.import.restore-backup")
      }
    }
    PhoneSection(L10n.text("Save a copy")) {
      if let exportedFilename {
        PhoneCard {
          FinancialContent(minHeight: 48) {
            PhoneRow(title: L10n.text("Saved in Files"), detail: exportedFilename, symbol: "checkmark.circle")
              .accessibilityIdentifier("phone.export.saved")
          }
        }
      }
      PhoneCard {
        exportRow(L10n.text("Database backup"), detail: L10n.text("Open this copy in Cockpit on Mac or iPhone."), kind: .backup)
        Divider().padding(.leading, 54)
        exportRow(L10n.text("Export PP XML"), detail: L10n.text("Exchange portfolios with Portfolio Performance."), kind: .xml)
        Divider().padding(.leading, 54)
        exportRow(L10n.text("Export CSV"), detail: L10n.text("Save transactions as a CSV file."), kind: .csv)
      }
    }
  }

  private func exportRow(_ title: String, detail: String, kind: PhoneExportKind) -> some View {
    Button { export(kind) } label: {
      PhoneRow(title: title, detail: detail, symbol: "square.and.arrow.up", next: true)
    }.buttonStyle(.plain)
  }

  private func subtitle(_ kind: PhoneImportKind) -> String {
    switch kind {
    case .backup: L10n.text("Copy a local portfolio from a Cockpit backup.")
    case .xml: L10n.text("Open an unencrypted Portfolio Performance XML.")
    case .pdf: L10n.text("Review bank statements before adding transactions.")
    case .csv: L10n.text("Map CSV columns and preview transactions before importing.")
    case .tradeRepublic: L10n.text("Trade Republic transaction export with date, category, type, amount and currency.")
    case .xtb: L10n.text("XTB Cash Operations export. The filename starts with the account currency, for example EUR_Konto.csv.")
    case .positions: L10n.text("Review holdings as purchase transactions.")
    case .securities: L10n.text("Preview new securities and changes to existing securities.")
    case .quotes: L10n.text("Import historical quotes for one security.")
    case .flex: L10n.text("Export from a Flex Query with trades and cash transactions.")
    }
  }
}

struct PhoneSettings: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  @Binding var hidden: Bool
  @Binding var showsInactiveAssets: Bool
  @State private var draft: SettingsDraft?
  @State private var expected: DocumentStamp?

  var body: some View {
    PhoneSection(L10n.text("General", key: "phone.settings.general")) {
      PhoneCard { PhoneLanguagePreference() }
    }
    PhoneSection(L10n.text("Quotes & providers")) {
      PhoneCard {
        button(L10n.text("Update quotes"), "arrow.clockwise", .quoteRefresh,
          detail: L10n.text("Quote data for this portfolio"))
          .accessibilityIdentifier("phone.settings.quote-refresh")
        Divider().padding(.leading, 54)
        button(L10n.text("Data freshness", key: "phone.settings.dataFreshness"), "clock.badge.checkmark", .marketData,
          detail: L10n.text("Last retrievals and data status"))
          .accessibilityIdentifier("phone.settings.market-data")
        Divider().padding(.leading, 54)
        button(L10n.text("Provider API keys"), "key", .apiKeys)
          .accessibilityIdentifier("phone.settings.provider-keys")
      }
    }
    PhoneSection(L10n.text("Connected accounts")) {
      PhoneCard {
        PhonePPAccountLink(account: model.ppAccount) { push(.ppAccount) }
      }
    }
    PhoneSection(L10n.text("Display", key: "phone.settings.display")) {
      PhoneCard {
        Toggle(L10n.text("Hide Values"), isOn: $hidden).padding(13)
        Toggle(L10n.text("Show Inactive Items"), isOn: $showsInactiveAssets).padding(13)
      }
    }
    PhoneSection(L10n.text("Portfolio")) {
      PhoneCard {
        if let draft {
          PhoneField(label: L10n.text("Base Currency"), value: Binding(get: { draft.currency },
            set: { self.draft?.currency = $0 })).padding(13)
          Button(L10n.text("Save")) {
            guard let expected, model.session.requireCurrentDocument(expected), draft.save(in: model.session) else { return }
            self.draft = SettingsDraft(document: model.document)
            self.expected = model.stamp
          }.disabled(draft.currency == model.document.baseCurrency).padding(13)
        }
        button(L10n.text("Report settings"), "slider.horizontal.3", .reportSettings)
        button(L10n.text("History"), "clock.arrow.circlepath", .history)
        if let status = model.session.linkedFileStatus {
          PhoneRow(title: L10n.text("Linked file"), detail: status, symbol: "icloud")
          if model.session.canRetryLinkedWrite {
            Button(L10n.text("Retry saving to linked file")) { model.session.retryLinkedWrite() }
              .padding(.horizontal, 13).frame(minHeight: 44)
          }
        }
      }
    }
    PhoneSection(L10n.text("Data dates")) {
      PhoneCard {
        retrieval(L10n.text("Quotes"), activity: model.marketDataActivity.quotes)
        Divider()
        retrieval(L10n.text("Exchange Rates"), activity: model.marketDataActivity.exchangeRates)
      }
    }
    PhoneSection(L10n.text("Help")) {
      PhoneCard {
        button(L10n.text("Get started"), "questionmark.circle", .onboarding)
        PhoneRow(title: "Cockpit", detail: L10n.text("Portfolios are stored locally."), symbol: "lock")
      }
    }
    Color.clear.frame(height: 0).onAppear {
      draft = SettingsDraft(document: model.document)
      expected = model.stamp
    }
  }

  private func retrieval(_ title: String, activity: MarketDataActivity.Retrieval) -> some View {
    let format = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(WorkbenchFormat.locale)
    let checked = activity.lastChecked.map { $0.formatted(format) } ?? L10n.text("Not recorded")
    let updated = activity.lastUpdated.map { $0.formatted(format) } ?? L10n.text("Not recorded")
    return VStack(alignment: .leading, spacing: 6) {
      PhoneRow(title: title, detail: L10n.text("Last checked"), symbol: "clock", value: checked, sensitive: false)
      PhoneRow(title: L10n.text("Last downloaded change"), value: updated, sensitive: false)
      if activity.failed {
        Label(L10n.text("The last retrieval did not complete successfully."), systemImage: "exclamationmark.circle")
          .font(.footnote).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
      }
    }
  }

  private func button(_ title: String, _ icon: String, _ route: PhoneRoute, detail: String? = nil) -> some View {
    Button { push(route) } label: { PhoneRow(title: title, detail: detail, symbol: icon, next: true) }
      .buttonStyle(.plain)
  }
}

private struct PhonePPAccountLink: View {
  @ObservedObject var account: PhonePPAccountSession
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      PhoneRow(title: "Portfolio Performance ID", detail: L10n.text(account.signedIn ? "Signed in" : "Not signed in"),
        symbol: "person.crop.circle", next: true)
    }.buttonStyle(.plain).accessibilityIdentifier("phone.settings.pp-account")
  }
}

struct PhoneHistory: View {
  @EnvironmentObject private var model: PhoneModel
  var body: some View {
    PhoneAction(title: L10n.text("Undo Last Change"), symbol: "arrow.uturn.backward") {
      model.session.undo()
    }.disabled(model.session.history.isEmpty)
    PhoneAction(title: L10n.text("Redo Change"), symbol: "arrow.uturn.forward", prominent: false) {
      model.session.redo()
    }.disabled(!model.session.redoAvailable)
    PhoneSection(L10n.text("Recent changes")) {
      if model.session.history.isEmpty { PhoneEmpty(title: L10n.text("No saved changes"), symbol: "clock") }
      else {
        PhoneCard {
          ForEach(model.session.history.reversed(), id: \.id) { change in
            PhoneRow(title: L10n.legacyText(change.description), symbol: "clock.arrow.circlepath")
          }
        }
      }
    }
  }
}

struct PhoneSearch: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  @State private var query = ""
  @State private var completed: Request?
  @State private var index: WorkbenchSearchIndex?

  private struct Request: Equatable {
    let stamp: DocumentStamp
    let hidden: Bool
  }

  var body: some View {
    let request = Request(stamp: model.stamp, hidden: hidden)
    PhoneField(label: L10n.text("Search in this portfolio"), value: $query)
    Group {
      if completed == request, let index {
        let matches = index.results(matching: query, visibility: visibility)
        if matches.isEmpty {
          PhoneEmpty(title: L10n.text("No Results"), symbol: "magnifyingglass")
        } else {
          PhoneSection(query.isEmpty ? L10n.text("Screens") : L10n.text("Results shown: %@", String(matches.count))) {
            PhoneCard {
              ForEach(matches) { result in
                Button { open(result.id) } label: {
                  PhoneRow(title: result.title, detail: result.subtitle, symbol: result.icon, next: true)
                }.buttonStyle(.plain)
              }
            }
          }
        }
      } else {
        ProgressView(L10n.text("Preparing Search")).frame(maxWidth: .infinity, minHeight: 80)
      }
    }.task(id: request) {
      let document = model.document
      let sections = AppSection.allCases.map { WorkbenchSearchSection($0, title: $0.phoneTitle) }
      let worker = Task.detached(priority: .userInitiated) {
        WorkbenchSearchIndex(document: document, sections: sections, hidesFinancialValues: request.hidden)
      }
      let result = await worker.value
      guard !Task.isCancelled else { return }
      index = result
      completed = request
    }
    .onChange(of: hidden) { if hidden { query = "" } }
  }

  private func open(_ destination: WorkbenchSearchDestination) {
    switch destination {
    case .section(let id):
      if let section = AppSection(rawValue: id) { push(section == .overview ? .home : .section(section)) }
    case .security(let id): push(.security(id))
    case .account(let id): push(.account(id))
    case .portfolio(let id): push(.portfolio(id))
    case .transaction(let id): push(.booking(id))
    }
  }
}

struct PhoneOnboarding: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var step: WalkthroughStep
  let push: (PhoneRoute) -> Void
  let close: () -> Void
  @AccessibilityFocusState private var headingFocused: Bool

  var body: some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 14) {
        Label(step.progressLabel, systemImage: step.symbol).font(.caption.weight(.semibold))
          .foregroundStyle(.secondary).accessibilityIdentifier("phone.tour.progress")
        Text(step.title).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
          .accessibilityFocused($headingFocused)
        Text(message).font(.body).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(18)
    }
    if let section = step.section, model.isReady {
      PhoneAction(title: L10n.text("Show %@", section.phoneTitle), symbol: step.symbol, prominent: false) {
        push(section == .overview ? .home : .section(section))
      }.accessibilityIdentifier("phone.tour.destination")
    } else if step == .file || step.isWorkbench && !model.isReady {
      PhoneAction(title: L10n.text("Portfolios"), symbol: "folder", prominent: false) { push(.documents) }
        .accessibilityIdentifier("phone.tour.destination")
    }
    PhoneAction(title: step == .welcome ? L10n.text("Start tour")
      : step == .finish ? L10n.text("Let's go") : L10n.text("Next"),
      symbol: step == .finish ? "checkmark" : "arrow.right") {
      if step == .finish { close() }
      else { step = WalkthroughStep.allCases[step.index + 1] }
    }.accessibilityIdentifier("phone.tour.next")
    if step != .welcome {
      PhoneAction(title: L10n.text("Previous step"), symbol: "arrow.left", prominent: false) {
        step = WalkthroughStep.allCases[step.index - 1]
      }.accessibilityIdentifier("phone.tour.previous")
    }
    PhoneAction(title: L10n.text("Skip tour"), symbol: "xmark", prominent: false, action: close)
      .accessibilityIdentifier("phone.tour.skip")
      .onAppear { headingFocused = true }
      .onChange(of: step) { headingFocused = true }
  }

  private var message: String {
    if step == .finish {
      return L10n.text("Use the eye button to hide amounts. You can replay this guide from Settings.")
    }
    return model.isReady ? step.message : step.emptyMessage
  }
}


struct PhoneAPIKeys: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var provider: QuoteAPIProvider = .finnhub
  @State private var input = ""
  @State private var saved = false
  @State private var deleting = false

  var body: some View {
    PhoneCard {
      Picker(L10n.text("Provider"), selection: $provider) {
        ForEach(QuoteAPIProvider.allCases) { Text($0.title).tag($0) }
      }.pickerStyle(.menu).padding(13).accessibilityIdentifier("phone.keys.provider")
      Divider()
      PhoneRow(title: saved ? L10n.text("API key saved") : L10n.text("No API key saved"),
        symbol: saved ? "key.fill" : "key")
      SecureField(L10n.text("API key"), text: $input).textFieldStyle(.roundedBorder)
        .padding([.horizontal, .bottom], 13)
    }
    PhoneAction(title: L10n.text("Save API key"), symbol: "checkmark") {
      update(input)
    }.disabled(WorkbenchFormat.trimmed(input).isEmpty)
    PhoneAction(title: L10n.text("Remove API key"), symbol: "trash", prominent: false) { deleting = true }
      .disabled(!saved)
      .confirmationDialog(L10n.text("Remove the saved API key?"), isPresented: $deleting, titleVisibility: .visible) {
        Button(L10n.text("Remove API key"), role: .destructive) { update("") }
      }
      .onAppear(perform: readStatus)
      .onChange(of: provider) { input = ""; readStatus() }
  }
  private func readStatus() {
    saved = model.isPreview ? false : QuoteAPIKeyStore.contains(provider)
  }
  private func update(_ value: String) {
    guard !model.isPreview else { return }
    do {
      try QuoteAPIKeyStore.save(value, for: provider)
      input = ""
      readStatus()
    } catch { model.error = error.localizedDescription }
  }
}
