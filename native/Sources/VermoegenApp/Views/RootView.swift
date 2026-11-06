import PortfolioCore
import SwiftUI

struct RootView: View {
  @ObservedObject var model: AppModel
  @Binding var hidesFinancialValues: Bool
  @State private var editor: NativeEditorPresentation?
  @State private var focusedSecurity: String?
  @State private var ledgerDetail: LedgerDetailTarget?
  @State private var contextualImport: BookingImportLaunch?
  @State private var bookingScope = BookingJournalScope.all
  @State private var bookingType = ""
  @State private var searching = false
  @State private var searchDestination: WorkbenchSearchDestination?
  @State private var assetVisibility = AssetVisibility.active

  var body: some View {
    NavigationSplitView {
      List(
        selection: Binding<AppSection?>(
          get: { model.selection },
          set: { value in
            if let value { model.selection = value }
          })
      ) {
        sidebarSection(
          "Portfolio",
          sections: [.overview, .securities, .accounts, .groups, .watchlists])
        sidebarSection(
          "Analyse", sections: [.performance, .allocation, .trades, .payments, .dashboards])
        sidebarSection("Buchungen & Import", sections: [.transactions, .plans, .transfer])
        sidebarSection("Verwaltung", sections: [.currencies, .settings])
      }
      .listStyle(.sidebar)
      .disabled(!model.databaseReady)
      .navigationSplitViewColumnWidth(min: 182, ideal: 216, max: 260)
      .safeAreaInset(edge: .top, spacing: 0) { sidebarBrand }
    } detail: {
      ScrollView {
        VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
          if model.databaseReady { sectionContent } else { DatabaseRecoveryPage(model: model) }
        }
        .id(model.documentIdentity)
        .frame(maxWidth: 1380, alignment: .leading)
        .padding(.horizontal, 26)
        .padding(.top, 24)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .id(model.selection == .accounts ? ledgerDetail : nil)
      .background(WorkbenchStyle.background)
      .toolbar { toolbar }
      .navigationTitle(model.databaseReady ? model.selection.title : "Vermögen öffnen")
    }
    .navigationSplitViewStyle(.balanced)
    .tint(WorkbenchStyle.accent)
    .environment(\.locale, WorkbenchFormat.locale)
    .background {
      PortfolioUndoShortcuts(model: model)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
    .onChange(of: model.documentIdentity) { _, _ in
      editor = nil
      focusedSecurity = nil
      ledgerDetail = nil
      contextualImport = nil
      bookingScope = .all
      bookingType = ""
      searchDestination = nil
      searching = false
      assetVisibility = .active
    }
    .onChange(of: model.databaseReady) { _, ready in
      if !ready {
        editor = nil
        ledgerDetail = nil
        contextualImport = nil
        searchDestination = nil
        searching = false
      }
    }
    .onChange(of: ledgerDetail?.resolve(in: model.document) != nil) { _, exists in
      if !exists { ledgerDetail = nil }
    }
    .onChange(of: model.selection) { _, section in
      if section != .transfer { contextualImport = nil }
    }
    .onChange(of: assetVisibility) { _, current in
      if let focusedSecurity,
        let security = model.document.securities.first(where: { $0.id == focusedSecurity }),
        !current.includes(retired: security.retired)
      {
        self.focusedSecurity = nil
      }
      if let owner = ledgerDetail?.resolve(in: model.document) {
        let retired = switch owner {
        case .account(let account): account.retired
        case .portfolio(let portfolio): portfolio.retired
        }
        if !current.includes(retired: retired) { ledgerDetail = nil }
      }
    }
    .sheet(item: $editor) { value in
      NativeEditorSheet(presentation: value, model: model)
    }
    .sheet(isPresented: $searching, onDismiss: finishSearch) {
      WorkbenchSearchSheet(
        document: model.document, stamp: DocumentStamp(model), sections: searchSections
      ) { destination in
        searchDestination = destination
        searching = false
      }
      .id(hidesFinancialValues)
    }
    .alert(
      "Aktion fehlgeschlagen",
      isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
    ) {
      Button("OK", role: .cancel) { model.error = nil }
    } message: {
      Text(hidesFinancialValues ? FinancialVisibility.hiddenLabel : model.error ?? "")
    }
    .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
    .environment(\.assetVisibility, assetVisibility)
    .environment(\.assetVisibilitySelection, $assetVisibility)
    .environment(\.hidesFinancialValues, hidesFinancialValues)
  }

  private var sidebarBrand: some View {
    HStack(spacing: 10) {
      Image(systemName: "chart.line.uptrend.xyaxis")
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 36, height: 36)
        .background(WorkbenchStyle.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text("Vermögen").font(.system(size: 16, weight: .semibold))
        Text("Portfolioverwaltung").font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
    }.padding(.horizontal, 14).padding(.vertical, 10)
  }

  private func sidebarSection(_ name: String, sections: [AppSection]) -> some View {
    Section(name) {
      ForEach(sections) { section in
        Label(section.title, systemImage: section.icon).tag(section)
      }
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    if model.databaseReady {
      ToolbarItemGroup(placement: .automatic) {
        Button {
          searching = true
        } label: {
          Label("Im Vermögen suchen", systemImage: "magnifyingglass")
        }
        .keyboardShortcut("k", modifiers: [.command])
        .help("Im Vermögen suchen (⌘K)")
        Menu {
          Toggle("Inaktive anzeigen", isOn: $assetVisibility.showsInactiveAssets)
        } label: {
          Label(
            "Filter",
            systemImage: assetVisibility == .all
              ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .help("Sichtbarkeit von Wertpapieren, Konten und Depots")
        .accessibilityValue(assetVisibility == .all ? "Inaktive sichtbar" : "Nur aktive sichtbar")
        Button {
          hidesFinancialValues.toggle()
        } label: {
          Label(
            financialVisibilityAction, systemImage: hidesFinancialValues ? "eye.slash" : "eye"
          )
          .labelStyle(.iconOnly)
        }
        .help(financialVisibilityAction)
        .accessibilityIdentifier("financial-visibility-toggle")
        .accessibilityValue(hidesFinancialValues ? FinancialVisibility.hiddenLabel : "Werte sichtbar")
        sectionToolbar
      }
    }
  }

  private var financialVisibilityAction: String {
    hidesFinancialValues ? "Werte einblenden" : "Werte ausblenden"
  }

  @ViewBuilder private var sectionToolbar: some View {
    if [
      .overview, .securities, .accounts, .groups, .performance, .allocation, .trades, .payments,
      .dashboards,
    ]
    .contains(model.selection) {
      DatePicker(
        "Bewertungsstichtag", selection: $model.valuationDate, displayedComponents: .date
      )
      .labelsHidden()
      .help("Bewertungsstichtag")
    }
    if [.overview, .transactions].contains(model.selection) {
      Button {
        let context: BookingContext
        if model.selection == .transactions {
          context = BookingContext(
            owner: bookingScope.target, type: bookingCreationType(bookingType))
        } else {
          switch model.reportScopeSelection {
          case .account(let id): context = BookingContext(owner: .account(id))
          case .portfolio(let id): context = BookingContext(owner: .portfolio(id))
          case .client, .group: context = BookingContext()
          }
        }
        createBooking(context)
      } label: {
        Label("Buchung erfassen", systemImage: "plus")
      }
      .help("Buchung erfassen")
      .disabled(model.document.accounts.isEmpty && model.document.portfolios.isEmpty)
    }
    if model.selection == .securities {
      Button {
        presentEditor(.security(nil))
      } label: {
        Label("Wertpapier hinzufügen", systemImage: "plus")
      }
    }
  }

  private var statusBar: some View {
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: 7) {
        Circle().fill(model.databaseReady ? WorkbenchStyle.teal : Color.secondary)
          .frame(width: 6, height: 6).accessibilityHidden(true)
        Text(model.databaseReady ? model.projectName : "Keine Datenbank geöffnet")
          .fontWeight(.medium).lineLimit(1)
        Spacer(minLength: 8)
        if model.busy { ProgressView().controlSize(.mini) }
        if model.databaseReady {
          Text(
            hidesFinancialValues
              ? FinancialVisibility.hiddenLabel
              : (model.status.isEmpty ? "Lokal gespeichert" : model.status)
          ).lineLimit(1)
        }
      }.font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 13).padding(.vertical, 5)
    }.background(.bar)
  }

  @ViewBuilder private var sectionContent: some View {
    switch model.selection {
    case .overview:
      OverviewPage(
        model: model, onSecurity: openSecurity, onImport: openGeneralImport,
        onFirstBooking: openFirstBooking, onAddPortfolio: { presentEditor(.portfolio(nil)) },
        onAllPositions: {
          focusedSecurity = nil
          model.selection = .securities
        },
        onAllocation: { model.selection = .allocation })
    case .securities:
      SecuritiesPage(model: model, focusedId: $focusedSecurity, edit: presentEditor)
    case .accounts:
      if let owner = ledgerDetail?.resolve(in: model.document) {
        LedgerDetailPage(
          model: model, owner: owner, back: { ledgerDetail = nil },
          onSecurity: openSecurity, openAccount: openLedgerDetail, openBookings: openBookings,
          importBookings: openContextImport, edit: presentEditor)
      } else {
        AccountsPage(
          model: model, edit: presentEditor, openDetail: openLedgerDetail,
          openBookings: openBookings)
      }
    case .groups:
      GroupedAccountsPage(model: model, onSecurity: openSecurity, openBookings: openBookings)
    case .transactions:
      BookingPage(
        model: model, scope: $bookingScope, type: $bookingType,
        create: createBooking, edit: editBooking, openDetail: openLedgerDetail,
        duplicate: openBookingCopy, onFirstBooking: openFirstBooking, onImport: openGeneralImport)
    case .performance:
      PerformancePage(model: model, onSecurity: openSecurity, edit: editBooking)
    case .allocation:
      AllocationPage(model: model, onSecurity: openSecurity)
    case .plans:
      PlansPage(model: model)
    case .dashboards:
      DashboardsPage(model: model, onSecurity: openSecurity)
    case .watchlists:
      WatchlistsPage(model: model, onSecurity: openSecurity)
    case .trades:
      TradesPage(model: model, onSecurity: openSecurity)
    case .payments:
      PaymentsPage(model: model, edit: editBooking, onSecurity: openSecurity)
    case .currencies:
      CurrenciesPage(model: model)
    case .transfer:
      if let launch = contextualImport {
        ContextualBookingImportPage(
          model: model, launch: launch, back: { closeContextImport(launch) },
          openGeneralImport: openGeneralImport)
      } else {
        TransferPage(model: model)
      }
    case .settings:
      SettingsPage(model: model)
    }
  }

  private func openSecurity(_ id: String) {
    focusedSecurity = id
    model.selection = .securities
  }

  private func openBookings(_ target: LedgerDetailTarget) {
    guard model.databaseReady, target.resolve(in: model.document) != nil else { return }
    bookingScope = .owner(target)
    bookingType = ""
    model.selection = .transactions
  }

  private func openLedgerDetail(_ target: LedgerDetailTarget) {
    guard model.databaseReady, target.resolve(in: model.document) != nil else { return }
    ledgerDetail = target
    model.selection = .accounts
  }

  private func openContextImport(_ target: LedgerDetailTarget, format: LedgerImportFormat) {
    guard model.databaseReady, target.resolve(in: model.document) != nil else { return }
    contextualImport = BookingImportLaunch(
      project: model.documentIdentity, target: target, format: format)
    model.selection = .transfer
  }

  private func closeContextImport(_ launch: BookingImportLaunch) {
    guard contextualImport?.id == launch.id else { return }
    contextualImport = nil
    guard model.databaseReady, model.documentIdentity == launch.project else { return }
    ledgerDetail = launch.target.resolve(in: model.document) == nil ? nil : launch.target
    model.selection = .accounts
  }

  private func openGeneralImport() {
    contextualImport = nil
    model.selection = .transfer
  }

  private func openFirstBooking() {
    switch FirstBookingAction(model.document) {
    case .addAccount: presentEditor(.account(nil))
    case .recordDeposit: createBooking(BookingContext(type: "DEPOSIT"))
    case nil: break
    }
  }

  private func presentEditor(_ value: NativeEditor) {
    guard model.databaseReady else { return }
    guard value.hasCurrentTarget(in: model.document) else {
      model.error = "Der Eintrag wurde geändert. Bitte wähle ihn erneut aus."
      return
    }
    editor = NativeEditorPresentation(value, model: model)
  }

  private func createBooking(_ context: BookingContext) {
    presentEditor(.transaction(nil, context: context))
  }

  private func editBooking(_ row: PortfolioCore.Transaction) {
    presentEditor(.transaction(editableTransaction(row, in: model.document)))
  }

  private func openBookingCopy(_ id: String, stamp: DocumentStamp) {
    guard model.databaseReady, stamp == DocumentStamp(model),
      let draft = BookingCopyDraft(sourceId: id, document: model.document, stamp: stamp)
    else {
      model.error = "Die Buchung wurde geändert. Wähle sie erneut aus."
      return
    }
    presentEditor(.bookingCopy(draft))
  }

  private var searchSections: [WorkbenchSearchSection] {
    AppSection.allCases.map { section in
      let keywords: [String]
      switch section {
      case .overview: keywords = ["Vermögen", "Bestände"]
      case .securities: keywords = ["Kurse", "Stammdaten"]
      case .accounts: keywords = ["Kontostand", "Depotbestand", "Saldoverlauf"]
      case .transactions: keywords = ["Journal", "Transaktionen"]
      case .transfer: keywords = ["Sicherung", "Backup", "XML", "CSV", "PDF", "Flex"]
      case .currencies: keywords = ["Wechselkurse", "Umrechner"]
      default: keywords = []
      }
      return WorkbenchSearchSection(
        id: section.rawValue, title: section.title, icon: section.icon, keywords: keywords)
    }
  }

  private func finishSearch() {
    let destination = searchDestination
    searchDestination = nil
    guard model.databaseReady, let destination else { return }
    switch destination {
    case .section(let key):
      guard let section = AppSection(rawValue: key) else { return }
      if section == .securities { focusedSecurity = nil }
      if section == .accounts { ledgerDetail = nil }
      if section == .transfer { contextualImport = nil }
      if section == .transactions {
        bookingScope = .all
        bookingType = ""
      }
      model.selection = section
    case .security(let id):
      openSecurity(id)
    case .account(let id):
      openLedgerDetail(.account(id))
    case .portfolio(let id):
      openLedgerDetail(.portfolio(id))
    case .transaction(let id):
      guard let row = model.document.transactions.first(where: { $0.id == id }) else { return }
      if let target = LedgerDetailTarget(row) { openBookings(target) }
      editBooking(row)
    }
  }
}
