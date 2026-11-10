import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneDocuments: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  let openBackup: () -> Void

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
            Button { model.open(entry) } label: {
              PhoneRow(title: entry.name,
                detail: entry.isAvailable ? L10n.text("Stored on this iPhone") : L10n.text("File unavailable"),
                symbol: "folder", next: entry.isAvailable)
            }.buttonStyle(.plain).disabled(!entry.isAvailable)
              .accessibilityIdentifier("phone.portfolio.recent")
            Divider().padding(.leading, 54)
          }
        }
      }
    }
    PhoneAction(title: L10n.text("New portfolio"), symbol: "plus") { push(.create) }
    PhoneAction(title: L10n.text("Open a backup"), symbol: "externaldrive", prominent: false, action: openBackup)
    if model.sampleURL != nil {
      PhoneAction(title: L10n.text("Open example portfolio"), symbol: "sparkles", prominent: false) {
        model.openSample()
      }.accessibilityIdentifier("phone.portfolio.example")
    }
    PhoneAction(title: L10n.text("Get started"), symbol: "questionmark.circle", prominent: false) {
      push(.onboarding)
    }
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
  let choose: (PhoneImportKind) -> Void
  let export: (PhoneExportKind) -> Void

  var body: some View {
    PhoneSection(L10n.text("Bring in data")) {
      PhoneCard {
        ForEach(PhoneImportKind.allCases) { kind in
          Button { choose(kind) } label: {
            PhoneRow(title: kind.title, detail: subtitle(kind), symbol: kind.symbol, next: true)
          }.buttonStyle(.plain).disabled(model.analyzing)
          if kind != PhoneImportKind.allCases.last { Divider().padding(.leading, 54) }
        }
      }
    }
    PhoneSection(L10n.text("Save a copy")) {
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
    case .csv: L10n.text("Preview transactions with standard CSV columns.")
    case .positions: L10n.text("Review holdings as purchase transactions.")
    case .securities: L10n.text("Preview new securities and changes to existing securities.")
    case .quotes: L10n.text("Import historical quotes for one security.")
    case .flex: L10n.text("Preview a Flex statement for one source account.")
    }
  }
}

struct PhoneImportDestinations: View {
  @EnvironmentObject private var model: PhoneModel
  let kind: PhoneImportKind
  @Binding var account: String
  @Binding var portfolio: String
  @Binding var security: String
  @Binding var delimiter: Character
  let choose: () -> Void

  var body: some View {
    PhoneCard { PhoneRow(title: kind.title, symbol: kind.symbol) }
    PhoneSection(L10n.text("Import destinations")) {
      PhoneCard {
        if kind.needsAccount {
        Picker(L10n.text("Cash account"), selection: $account) {
          Text(L10n.text("Select an account")).tag("")
          ForEach(model.document.accounts.filter { $0.retired != true }) { row in
            Text("\(row.name) · \(row.currency)").tag(row.id)
          }
        }.padding(13)
        Divider()
        Picker(L10n.text("Securities account"), selection: $portfolio) {
          Text(L10n.text("None")).tag("")
          ForEach(model.document.portfolios.filter { $0.retired != true }) { row in
            Text(row.name).tag(row.id)
          }
        }.padding(13)
        }
        if kind == .quotes {
          Picker(L10n.text("Security"), selection: $security) {
            Text(L10n.text("None")).tag("")
            ForEach(model.document.securities) { Text($0.name).tag($0.id) }
          }.padding(13)
        }
        if kind.isCSV {
          Divider()
          Picker(L10n.text("Delimiter"), selection: $delimiter) {
            Text(L10n.text("Semicolon")).tag(Character(";"))
            Text(L10n.text("Comma")).tag(Character(","))
            Text(L10n.text("Tab")).tag(Character("\t"))
          }.padding(13)
        }
      }
    }
    PhoneAction(title: L10n.text("Choose files"), symbol: "folder", action: choose)
      .disabled(model.analyzing || (kind.needsAccount && account.isEmpty)
        || (kind == .positions && portfolio.isEmpty) || (kind == .quotes && security.isEmpty))
    if model.analyzing {
      ProgressView(L10n.text("Preparing preview…")).frame(maxWidth: .infinity)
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
  @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.defaultLanguage.rawValue

  var body: some View {
    PhoneSection(L10n.text("Preferences")) {
      PhoneCard {
        Toggle(L10n.text("Hide Values"), isOn: $hidden).padding(13)
        Toggle(L10n.text("Show Inactive Items"), isOn: $showsInactiveAssets).padding(13)
        Divider()
        Picker(L10n.text("Language"), selection: $language) {
          ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
        }.padding(13)
        Text(L10n.text("Language changes apply the next time you launch Cockpit."))
          .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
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
        button(L10n.text("Provider API keys"), "key", .apiKeys)
        button(L10n.text("Import & Export"), "arrow.up.arrow.down", .section(.transfer))
        button(L10n.text("Switch portfolio"), "folder", .documents)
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

  private func button(_ title: String, _ icon: String, _ route: PhoneRoute) -> some View {
    Button { push(route) } label: { PhoneRow(title: title, symbol: icon, next: true) }
      .buttonStyle(.plain)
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
  let push: (PhoneRoute) -> Void
  @State private var query = ""
  var body: some View {
    PhoneField(label: L10n.text("Search in this portfolio"), value: $query)
    PhoneSection(L10n.text("Screens")) {
      PhoneCard {
        ForEach(AppSection.allCases.filter { matches($0.phoneTitle) }) { section in
          Button { push(.section(section)) } label: {
            PhoneRow(title: section.phoneTitle, symbol: section.icon, next: true)
          }.buttonStyle(.plain)
        }
      }
    }
    if !query.isEmpty {
      PhoneSection(L10n.text("Securities")) {
        PhoneCard {
          ForEach(model.document.securities.filter { matches($0.name) || matches($0.isin ?? "") }) { security in
            Button { push(.security(security.id)) } label: {
              PhoneRow(title: security.name, detail: security.isin, symbol: "chart.line.uptrend.xyaxis", next: true)
            }.buttonStyle(.plain)
          }
        }
      }
      PhoneSection(L10n.text("Cash accounts")) {
        PhoneCard {
          ForEach(model.document.accounts.filter { matches($0.name) }) { account in
            Button { push(.account(account.id)) } label: {
              PhoneRow(title: account.name, detail: account.currency, symbol: "building.columns", next: true)
            }.buttonStyle(.plain)
          }
        }
      }
    }
  }
  private func matches(_ text: String) -> Bool { query.isEmpty || text.localizedCaseInsensitiveContains(query) }
}

struct PhoneOnboarding: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(L10n.text("Your portfolio at a glance")).font(.largeTitle.weight(.bold))
      Text(L10n.text("A local workspace for your accounts, investments and returns."))
        .font(.subheadline).foregroundStyle(.secondary)
    }
    PhoneCard {
      PhoneRow(title: L10n.text("1. Open or create a portfolio"), detail: L10n.text("Start from a Cockpit backup or create an empty file."), symbol: "folder")
      Divider().padding(.leading, 54)
      PhoneRow(title: L10n.text("2. Add transactions"), detail: L10n.text("Enter a transaction or review an import first."), symbol: "list.bullet.rectangle")
      Divider().padding(.leading, 54)
      PhoneRow(title: L10n.text("3. Explore your results"), detail: L10n.text("Review performance, allocation and payments."), symbol: "chart.xyaxis.line")
    }
    PhoneAction(title: L10n.text("Portfolios"), symbol: "folder") { push(.documents) }
    if model.isReady {
      PhoneAction(title: L10n.text("Overview"), symbol: "chart.xyaxis.line", prominent: false) { push(.home) }
    }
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
      }.padding(13)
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
