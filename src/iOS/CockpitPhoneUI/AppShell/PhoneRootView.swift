import AppCharts
import AppContracts
import AppPresentation
import AppSession
import MarketDataState
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import SwiftUI
import UniformTypeIdentifiers

enum PhoneRoute: Hashable {
  case home, menu, documents, create, search, reportSettings, settingsReportSettings, overviewReportSettings, ledgerReportSettings, importSetup, review, confirmXML, confirmBackup
  case section(AppSection), watchlistAll, currencyConverter(Date)
  case security(String), account(String), portfolio(String), group(String), watchlist(String), plan(String)
  case holdings, overviewHoldings, holding(PhoneHoldingKey, entirePortfolio: Bool = false), trade(PhoneTradeSelection)
  case benchmark, riskReturn, performanceBreakdown(PhonePerformanceBreakdownPage)
  case dashboardEditor(String?, initialWidget: DashboardPosition? = nil)
  case newSecurityPlan(String), planRun(String), rebalancing, paymentsMatrix, taxonomyEditor(String?), chartProfiles(ChartProfileSet)
  case securityEvents(String), securityNote(String, Int?), stockSplit(String)
  case quoteHistory(String), quoteEditor(String, PriceEditTarget, String?)
  case journal(BookingJournalScope, initialDateRange: ClosedRange<Date>? = nil)
  case newLedgerBooking(LedgerDetailTarget)
  case newContextBooking(BookingContext)
  case marketData, quoteRefresh, indexCurrencyRepair(String?)
  case booking(String), copyBooking(PhoneBookingCopy), editBooking(String?), editEntity(PhoneEntity, String?), history, onboarding, apiKeys, ppAccount

  var title: String {
    switch self {
    case .home: L10n.text("Overview")
    case .menu: L10n.text("More")
    case .documents: L10n.text("Portfolios")
    case .create: L10n.text("New portfolio")
    case .search: L10n.text("Search")
    case .reportSettings, .settingsReportSettings, .overviewReportSettings, .ledgerReportSettings: L10n.text("Report settings")
    case .importSetup: L10n.text("Import destinations")
    case .review: L10n.text("Import preview")
    case .confirmXML: L10n.text("Review PP XML")
    case .confirmBackup: L10n.text("Restore database backup")
    case .section(let section): section.phoneTitle
    case .currencyConverter: L10n.text("Currencies")
    case .security: L10n.text("Security Details")
    case .account: L10n.text("Account details")
    case .portfolio: L10n.text("Portfolio details")
    case .group: L10n.text("Account Group")
    case .watchlist: L10n.text("Watchlist")
    case .watchlistAll: L10n.text("All Watchlists")
    case .plan: L10n.text("Investment Plan")
    case .securityEvents: L10n.text("Security Events")
    case .securityNote(_, let index): L10n.text(index == nil ? "Add security note" : "Edit security note")
    case .stockSplit: L10n.text("Record stock split")
    case .quoteHistory: L10n.text("Quotes")
    case .quoteEditor(_, let target, let date):
      switch (target, date) {
      case (.latest, nil): L10n.text("Add latest quote")
      case (.latest, _): L10n.text("Edit latest quote")
      case (.history, nil): L10n.text("Enter Historical Quote")
      case (.history, _): L10n.text("Edit historical quote")
      }
    case .booking: L10n.text("Transaction details")
    case .copyBooking: L10n.text("Duplicate transaction …")
    case .journal: L10n.text("Transactions")
    case .newLedgerBooking, .newContextBooking: L10n.text("New transaction")
    case .editBooking(let id): id == nil ? L10n.text("New transaction") : L10n.text("Edit Transaction")
    case .editEntity(let kind, let id): id == nil ? L10n.text("Add %@", kind.title) : L10n.text("Edit %@", kind.title)
    case .history: L10n.text("History")
    case .marketData: L10n.text("Data freshness")
    case .quoteRefresh: L10n.text("Update quotes")
    case .indexCurrencyRepair: L10n.text("Correct index currency")
    case .onboarding: L10n.text("Get started")
    case .apiKeys: L10n.text("Provider API keys")
    case .ppAccount: "Portfolio Performance ID"
    case .rebalancing: L10n.text("Rebalancing")
    case .taxonomyEditor(let id): L10n.text(id == nil ? "New Classification" : "Edit Classification")
    case .paymentsMatrix: L10n.text("Payment matrix")
    case .newSecurityPlan: L10n.text("Add investment plan")
    case .planRun: L10n.text("Generate plan transactions")
    case .chartProfiles: L10n.text("Chart Profiles")
    case .benchmark: L10n.text("Benchmark")
    case .riskReturn: L10n.text("Risk and Return")
    case .trade: L10n.text("Trade details")
    case .holdings, .overviewHoldings: L10n.text("Holdings")
    case .holding: L10n.text("Position details")
    case .performanceBreakdown(let page): page.title
    case .dashboardEditor(let id, _): id == nil ? L10n.text("New dashboard") : L10n.text("Edit dashboard")
    }
  }
}

enum PhoneExportKind {
  case backup, xml, csv
  var type: UTType {
    switch self {
    case .backup: PhoneImportKind.backup.type
    case .xml: .xml
    case .csv: .commaSeparatedText
    }
  }
  var name: String {
    switch self {
    case .backup: "Cockpit-Backup.sqlite"
    case .xml: "Cockpit.xml"
    case .csv: "Cockpit-Transactions.csv"
    }
  }
}

private struct PhoneExportRequest: Identifiable {
  let id = UUID()
  let kind: PhoneExportKind
  let document: PhoneExport
}

@MainActor public struct PhoneRootView: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var typeSize
  @StateObject private var model: PhoneModel
  @AppStorage("showsInactiveAssets") private var showsInactiveAssets = false
  @AppStorage("hidesFinancialValues") private var hidesFinancialValues = false
  @State private var path: [PhoneRoute]
  @State private var importKind = PhoneImportKind.backup
  @State private var isImporting = false
  #if os(iOS)
  @State private var isChoosingBackup = false
  #endif
  @State private var importStamp: DocumentStamp?
  @State private var restoresCurrentPortfolio = false
  @State private var linksPortfolioFile = false
  @State private var backupToRestore: PhoneModel.BackupRestoreRequest?
  @State private var recentToRelocate: RecentPortfolio?
  @State private var isExporting = false
  @State private var exportRequest: PhoneExportRequest?
  @State private var exportedFilename: String?
  @State private var showsSecuritiesHoldings = false
  @State private var showsClassifications = false
  #if DEBUG && os(iOS)
  private var usesLinkedConflictFixture = false
  #endif
  private var previewsReportLoading = false
  private var previewsExpandedUnassignedPositions = false
  private var previewWritePhase: PortfolioWritePhase?
  private let previewSheet: PhonePreviewSheet?
  @State private var selectedTaxonomy = ""
  @State private var selectedDashboard = ""
  @State private var selectedPerformanceProfile = ""
  @State private var selectedBenchmark = ""
  @State private var walkthroughStep = WalkthroughStep.welcome
  @State private var tradeFilters = PhoneTradeFilters()
  @State private var contextualLedger: LedgerDetailTarget?
  @State private var importOptions = PhoneImportOptions()
  @State private var flexTargets: [String: PhoneFlexTarget] = [:]

  public init(sampleURL: URL? = nil) {
    #if DEBUG
    let args = ProcessInfo.processInfo.arguments
    if let index = args.firstIndex(of: "--phone-scene"), args.indices.contains(index + 1),
      let sampleURL,
      let (model, route, kind) = try? PhonePreviewScenes.make(args[index + 1], fixture: sampleURL,
        directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    {
      self.init(preview: model, route: route, kind: kind, sceneID: args[index + 1])
      return
    }
    #if os(iOS)
    if let index = args.firstIndex(of: "--phone-test-session"), args.indices.contains(index + 1),
      let token = UUID(uuidString: args[index + 1]) {
      let data = URL.applicationSupportDirectory.appendingPathComponent("UITests/\(token)", isDirectory: true)
      let preferences = UserDefaults(suiteName: "Cockpit.UITests.\(token)")
      let reportDate = ProcessInfo.processInfo.environment["COCKPIT_TEST_REPORT_DATE"].flatMap(WorkbenchFormat.day)
      if args.contains("--phone-test-pp-account") {
        self.init(preview: PhoneModel(directory: data, sampleURL: sampleURL, reportPreferences: preferences,
          ppAccount: PhoneTestPPStorage.account()), route: .home)
      } else if args.contains("--phone-test-market-data") {
        var downloads = QuoteDownloads()
        downloads.today = { "2025-06-30" }
        downloads.historical = { security, _, _, _ in
          QuoteResult(prices: [Price(date: "2025-06-27", value: "123.45")], source: security.feed ?? "")
        }
        downloads.latest = { security, _, _ in
          LatestQuote(price: Price(date: "2025-06-30", value: "101.9"), source: security.feed ?? "")
        }
        var dividendDownloads = DividendDownloads()
        dividendDownloads.hasKey = { true }
        dividendDownloads.readKey = { "synthetic-key" }
        dividendDownloads.events = { _, _ in
          try parseDivvyDiaryDividends(Data("""
            {"dividends":[{"exDate":"2025-06-24","payDate":"2025-06-27","amount":3.42,"currency":"EUR"}]}
            """.utf8))
        }
        self.init(preview: PhoneModel(directory: data, sampleURL: sampleURL, reportPreferences: preferences,
          quoteDownloads: downloads, valuationDate: reportDate, securitySearch: { query, provider, _ in
            guard query.localizedStandardContains("synthetic") else { return SecuritySearchResponse(results: []) }
            return SecuritySearchResponse(results: [SecuritySearchResult(provider: provider,
              symbol: provider == "PP" ? "SYNTH.PP" : "SYNTH.YH",
              name: provider == "PP" ? "Synthetic PP listing" : "Synthetic Yahoo listing", currency: "EUR")])
          },
          dividendDownloads: dividendDownloads, downloadRates: {
            [
              ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: "1.02"),
              ExchangeRate(date: "2025-06-27", baseCurrency: "EUR", currency: "USD", rate: "1.17"),
              ExchangeRate(date: "2025-06-30", baseCurrency: "EUR", currency: "USD", rate: "1.18"),
              ExchangeRate(date: "2025-06-27", baseCurrency: "EUR", currency: "CHF", rate: "0.94"),
              ExchangeRate(date: "2025-06-30", baseCurrency: "EUR", currency: "CHF", rate: "0.95"),
            ]
          }), route: .home)
      } else {
        let model = PhoneModel(directory: data, sampleURL: sampleURL, reportPreferences: preferences, valuationDate: reportDate)
        self.init(preview: model, route: .home)
        usesLinkedConflictFixture = args.contains("--phone-test-linked-conflict")
      }
      _hidesFinancialValues = AppStorage(wrappedValue: false, "hidesFinancialValues", store: preferences)
      _showsInactiveAssets = AppStorage(wrappedValue: false, "showsInactiveAssets", store: preferences)
      return
    }
    #endif
    #endif
    let data = URL.applicationSupportDirectory.appendingPathComponent("Cockpit/Portfolios", isDirectory: true)
    self.init(preview: PhoneModel(directory: data, sampleURL: sampleURL), route: .home)
  }

  init(preview model: PhoneModel, route: PhoneRoute, kind: PhoneImportKind = .backup, sceneID: String? = nil) {
    _model = StateObject(wrappedValue: model)
    previewsReportLoading = sceneID?.hasSuffix("-loading") == true
    previewsExpandedUnassignedPositions = sceneID == "allocation-classifications-unassigned"
    previewWritePhase = sceneID == "portfolio-updating" || sceneID == "settings-portfolio-saving" ? .saving : nil
    previewSheet = switch sceneID {
    case "allocation-scope-picker": .allocationScope
    case "trades-filters": .tradeFilters
    case "plan-book-month": .planMonth
    case "security-edit-manual-quotes": .quoteSources
    default: nil
    }
    _showsClassifications = State(initialValue: sceneID == "allocation-loading"
      || sceneID?.hasPrefix("allocation-classifications") == true)
    let ancestor: PhoneRoute = switch route {
    case .security, .quoteHistory, .quoteEditor,
      .securityEvents, .securityNote, .stockSplit, .editEntity(.security, _): .section(.securities)
    case .booking, .copyBooking, .editBooking, .journal, .newLedgerBooking: .section(.transactions)
    case .benchmark, .riskReturn, .performanceBreakdown, .chartProfiles(.performance): .section(.performance)
    case .settingsReportSettings: .section(.settings)
    case .quoteRefresh, .ppAccount, .apiKeys, .marketData, .section(.settings), .section(.transactions),
      .section(.allocation), .section(.dashboards), .section(.trades), .section(.payments): .menu
    default: .home
    }
    let startsAtRoot = [.home, .documents, .menu, .section(.securities), .section(.performance)].contains(route)
    let initialPath = startsAtRoot ? [route]
      : ancestor == .section(.transactions) ? [.menu, ancestor, route] : [ancestor, route]
    _path = State(initialValue: initialPath)
    _importKind = State(initialValue: kind)
    _showsSecuritiesHoldings = State(initialValue: model.showsPreviewHoldings)
    if route == .benchmark, model.isPreview {
      _selectedBenchmark = State(initialValue: model.document.securities.first?.id ?? "")
    }
    #if DEBUG
    if route == .confirmBackup, model.isPreview {
      _backupToRestore = State(initialValue: PhoneModel.BackupRestoreRequest(
        expected: model.stamp, filename: "Cockpit-Backup.sqlite", name: model.session.projectName,
        document: model.document))
    }
    #endif
    if route == .importSetup {
      var options = PhoneImportOptions()
      options.account = model.document.accounts.first?.id ?? ""
      options.portfolio = model.document.portfolios.first?.id ?? ""
      options.security = model.document.securities.first?.id ?? ""
      _importOptions = State(initialValue: options)
    }
  }

  private var route: PhoneRoute { path.last ?? .home }
  private var renderedRoute: PhoneRoute {
    if route == .onboarding { return walkthroughStep.phoneRoute(ready: model.isReady) }
    return !model.isReady && route == .home ? .documents : route
  }

  private var showsTask: Bool {
    switch renderedRoute {
    case .editBooking, .newLedgerBooking, .newContextBooking, .copyBooking, .review, .chartProfiles, .dashboardEditor: true
    default: false
    }
  }

  private var pageTitle: String {
    if case .security(let id) = renderedRoute, let security = model.security(id) { return security.name }
    return renderedRoute.title
  }

  private var isSecurityDetail: Bool {
    if case .security = renderedRoute { return true }
    return false
  }

  private var assetVisibility: AssetVisibility { showsInactiveAssets ? .all : .active }

  private var isReportScopeHidden: Bool {
    switch model.reportScopeSelection {
    case .account(let id): !assetVisibility.accounts(in: model.document).contains { $0.id == id }
    case .portfolio(let id): !assetVisibility.portfolios(in: model.document).contains { $0.id == id }
    case .client, .group: false
    }
  }

  public var body: some View {
    VStack(spacing: 0) {
      header
      if let phase = previewWritePhase ?? model.session.portfolioWritePhase {
        writeStatus(phase)
      }
      if let error = model.error {
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: "exclamationmark.circle")
          FinancialContent(minHeight: 32) { Text(L10n.legacyText(error)).font(.footnote) }
          Button { model.error = nil } label: { Image(systemName: "xmark").frame(width: 32, height: 32) }
            .buttonStyle(.plain).accessibilityLabel(L10n.text("Close"))
        }
        .foregroundStyle(.red)
        .padding(.horizontal, 16)
      }
      if showsTask {
        content(renderedRoute).id(renderedRoute)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
            content(renderedRoute)
              .disabled(route == .onboarding && walkthroughStep.isWorkbench && !model.isReady)
          }
            .padding(.horizontal, 16).padding(.vertical, PhoneControlMetrics.pageVerticalInset)
            .padding(.bottom, route == .onboarding && walkthroughStep != .welcome && walkthroughStep != .finish ? 260 : 0)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .id(renderedRoute)
        .defaultScrollAnchor(.top)
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .overlayPreferenceValue(PhoneTourAnchor.self) { anchor in
          if route == .onboarding {
            PhoneOnboarding(step: walkthroughStep, anchor: anchor,
              move: { walkthroughStep = $0 }, close: back)
              .id(walkthroughStep)
          }
        }
        .phoneBottomBar {
          if model.isReady { bottomBar }
        }
      }
    }
    .environment(\.phoneTour, route == .onboarding ? walkthroughStep : nil)
    .allowsHitTesting(model.fileLoad == nil)
    .accessibilityHidden(model.fileLoad != nil)
    .overlay {
      if let fileLoad = model.fileLoad {
        PhonePortfolioLoading(title: fileLoad.title)
      }
    }
    .background(PhoneTheme.canvas(scheme).ignoresSafeArea())
    #if os(iOS)
    .background(PhonePPBrowser(account: model.ppAccount).frame(width: 0, height: 0))
    #endif
    .foregroundStyle(.primary)
    .tint(PhoneTheme.accent(scheme))
    .environment(\.locale, AppLanguage.current.locale)
    .environment(\.assetVisibility, assetVisibility)
    .environment(\.hidesFinancialValues, hidesFinancialValues || model.hidden)
    .environment(\.previewsReportLoading, previewsReportLoading)
    .environment(\.previewsExpandedUnassignedPositions, previewsExpandedUnassignedPositions)
    .environment(\.phonePreviewSheet, previewSheet)
    .environmentObject(model)
    .onChange(of: isReportScopeHidden, initial: true) { _, hidden in
      if hidden { model.reportScopeSelection = .client }
    }
    .task {
      #if DEBUG && os(iOS)
      if usesLinkedConflictFixture && model.session.recentPortfolios.isEmpty {
        model.prepareLinkedConflictFixture()
        return
      }
      let arguments = ProcessInfo.processInfo.arguments
      model.start(openExampleIfEmpty: arguments.contains("--phone-test-session")
        && arguments.contains("--phone-test-open-example"))
      #else
      model.start()
      #endif
    }
    #if os(iOS)
    .background {
      PhoneBackupPicker(isRequested: isChoosingBackup, asCopy: !linksPortfolioFile) { urls in
        isChoosingBackup = false
        readFiles(.success(urls))
      }
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
    }
    #endif
    .fileImporter(isPresented: $isImporting, allowedContentTypes: importKind.types,
      allowsMultipleSelection: importKind == .pdf, onCompletion: readFiles)
    .fileExporter(isPresented: $isExporting, document: exportRequest?.document,
      contentTypes: exportRequest.map { [$0.kind.type] } ?? [],
      defaultFilename: exportRequest?.kind.name, onCompletion: { result in
        exportRequest = nil
        switch result {
        case .success(let url): exportedFilename = url.lastPathComponent
        case .failure(let error): model.error = error.localizedDescription
        }
      }, onCancellation: { exportRequest = nil })
    .onChange(of: exportRequest?.id) { _, id in
      if id != nil { isExporting = true }
    }
    .onChange(of: model.session.documentIdentity) {
      showsSecuritiesHoldings = false
      selectedTaxonomy = ""
      selectedDashboard = ""
      exportedFilename = nil
      backupToRestore = nil
      selectedPerformanceProfile = ""
      selectedBenchmark = ""
      tradeFilters = PhoneTradeFilters()
      if path.contains(.onboarding), [.file, .overview].contains(walkthroughStep), model.isReady {
        walkthroughStep = .overview
        path = [.home, .onboarding]
      } else if route != .home {
        path = [.home]
      }
    }
    .onChange(of: model.xmlRequest?.id) {
      if model.xmlRequest != nil { push(.confirmXML) }
    }
    .onChange(of: model.flexDraft?.id) { flexTargets = [:] }
    .onChange(of: model.importReview?.id) {
      if model.importReview != nil { push(.review) }
    }
    .onChange(of: scenePhase) {
      if scenePhase == .active, model.isReady { model.runDuePlans() }
    }
  }

  private func writeStatus(_ phase: PortfolioWritePhase) -> some View {
    HStack(spacing: 12) {
      ProgressView().tint(PhoneTheme.accent(scheme)).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(phase.title).font(.subheadline.weight(.semibold))
        Text(phase.detail).font(.caption).foregroundStyle(.secondary)
      }
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 14).padding(.vertical, 9)
    .cockpitGlass(in: RoundedRectangle(cornerRadius: 18), fallback: .regularMaterial)
    .frame(maxWidth: 580)
    .padding(.horizontal, 16).padding(.bottom, 4)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("phone.portfolio.write-status")
  }

  private var header: some View {
    Group {
      if showsTask {
        VStack(alignment: .leading, spacing: 0) {
          HStack {
            Button(role: .cancel, action: back) {
              Text(L10n.text("Cancel"))
                .font(.subheadline.weight(.semibold)).foregroundStyle(PhoneTheme.accent(scheme))
                .padding(.horizontal, 12)
                .frame(minHeight: PhoneControlMetrics.surfaceHeight)
                .cockpitGlass(in: Capsule(), interactive: true, fallback: .regularMaterial)
                .frame(minWidth: PhoneControlMetrics.touchSize, minHeight: PhoneControlMetrics.touchSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.task.cancel")
            Spacer(minLength: 0)
            if model.isReady {
              privacyButton
                .phoneControlGlass(in: Circle())
            }
          }
          headerTitle
        }.padding(.bottom, 2)
      } else {
        navigationHeader
      }
    }
    .padding(.horizontal, 16).padding(.vertical, 4)
  }

  private var headerTitle: some View {
    Text(pageTitle).font(WorkbenchStyle.pageTitleFont)
      .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("phone.page.title")
  }

  private func navigationSymbol(_ name: String, weight: Font.Weight = .medium) -> some View {
    Image(systemName: name)
      .font(.subheadline.weight(weight))
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .frame(width: PhoneControlMetrics.surfaceHeight, height: PhoneControlMetrics.surfaceHeight)
  }

  private var privacyButton: some View {
    Button { hidesFinancialValues.toggle() } label: {
      navigationSymbol(hidesFinancialValues || model.hidden ? "eye.slash" : "eye")
        .background {
          if route == .onboarding && walkthroughStep == .finish {
            Circle().stroke(PhoneTheme.accent(scheme), lineWidth: 2).allowsHitTesting(false)
          }
        }
        .background(Color.primary.opacity(isSecurityDetail ? 0.055 : 0), in: Circle())
        .frame(width: PhoneControlMetrics.touchSize, height: PhoneControlMetrics.touchSize)
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityIdentifier("phone.privacy")
      .accessibilityLabel(hidesFinancialValues ? L10n.text("Show Values") : L10n.text("Hide Values"))
  }

  @ViewBuilder private var navigationHeader: some View {
    if isSecurityDetail {
      navigationRow { PhoneSecurityTitle(title: pageTitle).id(pageTitle) }
    } else if typeSize.isAccessibilitySize {
      stackedNavigationHeader
    } else {
      ViewThatFits(in: .horizontal) {
        navigationRow { headerTitle.frame(maxWidth: .infinity, alignment: .leading) }
        stackedNavigationHeader
      }
    }
  }

  private func navigationRow(@ViewBuilder center: () -> some View) -> some View {
    HStack(spacing: 8) {
      navigationControl
      center()
      navigationActions
    }
  }

  private var stackedNavigationHeader: some View {
    VStack(alignment: .leading, spacing: 4) {
      navigationRow { Spacer(minLength: 0) }
      headerTitle
    }
  }

  @ViewBuilder private var navigationControl: some View {
    if path.count > 1 && route != .onboarding {
      Button(action: back) {
        navigationSymbol("chevron.left", weight: .semibold)
          .cockpitGlass(in: Circle(), interactive: true, fallback: .regularMaterial)
          .frame(width: PhoneControlMetrics.touchSize, height: PhoneControlMetrics.touchSize)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain).accessibilityLabel(L10n.text("Back"))
      .accessibilityIdentifier("phone.header.back")
    } else if !model.isReady {
      Image(systemName: "chart.xyaxis.line")
        .font(.title3.weight(.semibold))
        .foregroundStyle(PhoneTheme.mint)
        .frame(width: 44, height: 44)
        .background(PhoneTheme.ink, in: RoundedRectangle(cornerRadius: 13))
        .accessibilityHidden(true)
    }
  }

  @ViewBuilder private var navigationActions: some View {
    if model.isReady {
      HStack(spacing: 0) {
        Button { push(.search) } label: {
          navigationSymbol("magnifyingglass")
            .background(Color.primary.opacity(isSecurityDetail ? 0.055 : 0), in: Circle())
            .frame(width: PhoneControlMetrics.touchSize, height: PhoneControlMetrics.touchSize)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(L10n.text("Search"))
        privacyButton
        Button { push(.newContextBooking(BookingContext())) } label: {
          navigationSymbol("plus")
            .background(Color.primary.opacity(isSecurityDetail ? 0.055 : 0), in: Circle())
            .frame(width: PhoneControlMetrics.touchSize, height: PhoneControlMetrics.touchSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("Record Transaction"))
        .accessibilityIdentifier("phone.record-transaction")
        .disabled(model.session.isOpeningDatabase
          || (model.document.accounts.isEmpty && model.document.portfolios.isEmpty))
      }
      .phoneControlGlass(in: Capsule())
    }
  }

  private var selectedTab: PhoneRoute {
    if route == .onboarding { return renderedRoute == .home ? .home : .menu }
    for ancestor in path.reversed() {
      switch ancestor {
      case .home, .section(.overview): return .home
      case .section(.securities), .section(.performance): return ancestor
      case .menu, .section: return .menu
      default: continue
      }
    }
    return .menu
  }

  private var bottomBar: some View {
    HStack(spacing: 4) {
      tab(.home, title: L10n.text("Overview"), icon: "chart.xyaxis.line", selected: selectedTab == .home)
      tab(.section(.performance), title: L10n.text("Performance"), icon: "gauge.with.dots.needle.50percent",
          selected: selectedTab == .section(.performance))
        .accessibilityIdentifier("phone.tab.performance")
      tab(.section(.securities), title: L10n.text("Securities"), icon: "chart.bar.xaxis",
          selected: selectedTab == .section(.securities))
        .accessibilityIdentifier("phone.tab.securities")
      tab(.menu, title: L10n.text("More"), icon: "ellipsis", selected: selectedTab == .menu)
        .accessibilityIdentifier("phone.tab.more")
    }
    .padding(2)
    .cockpitGlass(in: Capsule(), fallback: .regularMaterial)
    .frame(maxWidth: 550)
    .padding(.horizontal, 16)
    .padding(.vertical, 3)
    .frame(maxWidth: .infinity)
    .background {
      let canvas = PhoneTheme.canvas(scheme)
      LinearGradient(stops: [
        .init(color: canvas.opacity(0), location: 0),
        .init(color: canvas.opacity(0.90), location: 0.34),
        .init(color: canvas, location: 0.72),
      ], startPoint: .top, endPoint: .bottom)
      .ignoresSafeArea(edges: .bottom)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  private func tab(_ target: PhoneRoute, title: String, icon: String, selected: Bool) -> some View {
    Button {
      dismissKeyboard()
      clearPendingImport()
      path = [target]
    } label: {
      VStack(spacing: 1) {
        Image(systemName: icon).font(.subheadline.weight(selected ? .semibold : .regular))
          .frame(minHeight: 18)
          .accessibilityHidden(true)
        Text(title).font(.caption2.weight(selected ? .bold : .medium))
          .multilineTextAlignment(.center)
          .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
          .minimumScaleFactor(0.82)
      }
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .foregroundStyle(selected ? PhoneTheme.accent(scheme) : Color.secondary)
      .padding(.vertical, 2)
      .frame(maxWidth: .infinity, minHeight: PhoneControlMetrics.surfaceHeight)
      .background(
        selected ? PhoneTheme.accent(scheme).opacity(scheme == .dark ? 0.19 : 0.13) : .clear,
        in: Capsule())
      .frame(minHeight: PhoneControlMetrics.touchSize)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func push(_ target: PhoneRoute) {
    guard route != target else { return }
    dismissKeyboard()
    if target == .onboarding { walkthroughStep = .welcome }
    path.append(target)
  }

  private func back() {
    dismissKeyboard()
    if route == .review { model.cancelImport(keepingFlex: importKind == .flex) }
    if route == .importSetup { model.cancelImport() }
    if route == .confirmXML { model.xmlRequest = nil }
    if route == .confirmBackup { backupToRestore = nil }
    if path.count > 1 { path.removeLast() } else { path = [.home] }
  }

  private func clearPendingImport() {
    model.cancelImport()
    backupToRestore = nil
  }

  private func closeDeletedEntity(_ kind: PhoneEntity, id: String?) {
    var remaining = path
    _ = remaining.popLast()
    if let id, remaining.last == kind.route(id) { _ = remaining.popLast() }
    path = remaining.isEmpty ? [.home] : remaining
  }

  @ViewBuilder private func content(_ route: PhoneRoute) -> some View {
    let closeCurrent = { if self.route == route { back() } }
    switch route {
    case .home, .section(.overview): PhoneOverview(push: push)
    case .menu: PhoneMenu(push: push)
    case .documents: PhoneDocuments(push: push, openBackup: { choose(.backup) },
      linkFile: { choose(.backup, linkFile: true) },
      locateBackup: { choose(.backup, replacing: $0, linkFile: $0.linkedBookmark != nil) })
    case .create: PhoneCreate(close: back)
    case .search: PhoneSearch(push: push)
    case .reportSettings: PhoneReportSettings()
    case .settingsReportSettings: PhoneReportSettings(showsPrivacyPolicy: true)
    case .overviewReportSettings, .ledgerReportSettings: PhoneReportSettings(showsScope: false)
    case .section(.transfer):
      PhoneTransfer(exportedFilename: exportedFilename, choose: { beginImport($0) },
        restore: { choose(.backup, restoreCurrent: true) }, export: export)
    case .section(.settings):
      PhoneSettings(push: push, hidden: $hidesFinancialValues,
        showsInactiveAssets: $showsInactiveAssets, previewingSave: previewWritePhase != nil)
    case .section(.dashboards): PhoneDashboards(selectedID: $selectedDashboard, push: push)
    case .section(.performance): PhonePerformance(selection: $selectedPerformanceProfile, push: push)
    case .currencyConverter(let date):
      PhoneCurrencies(startsWithConverter: true, initialDate: date)
    case .section(let section):
      PhoneSectionPage(showsClassifications: $showsClassifications, selectedTaxonomy: $selectedTaxonomy,
        showsSecuritiesHoldings: $showsSecuritiesHoldings, section: section, tradeFilters: $tradeFilters, push: push)
    case .importSetup:
      PhoneImportDestinations(options: $importOptions, flexTargets: $flexTargets,
        kind: importKind, contextualLedger: contextualLedger, choose: { choose(importKind) })
    case .review:
      if let review = model.importReview {
        PhoneImportReviewPage(review: review) {
          if route == .review, model.importReview?.id == review.id { back() }
        }
      }
    case .confirmXML:
      if let request = model.xmlRequest {
        PhoneCard {
          PhoneRow(title: request.url.lastPathComponent, detail: L10n.text("This replaces the open portfolio."),
            symbol: "doc.badge.arrow.up")
          PhoneRow(title: L10n.text("Transactions"), value: String(request.document.transactions.count), sensitive: false)
          PhoneRow(title: L10n.text("Securities"), value: String(request.document.securities.count), sensitive: false)
        }
        PhoneAction(title: L10n.text("Replace portfolio"), symbol: "arrow.trianglehead.clockwise") {
          Task {
            if await model.session.applyXMLImportInBackground(request), route == .confirmXML { path = [.home] }
          }
        }.accessibilityIdentifier("phone.xml.apply").disabled(model.session.isSavingPortfolio)
        PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: back)
          .accessibilityIdentifier("phone.xml.cancel")
      }
    case .confirmBackup:
      if let backup = backupToRestore {
        PhoneCard {
          FinancialContent(minHeight: 48) {
            PhoneRow(title: backup.name, detail: backup.filename, symbol: "externaldrive")
          }
          PhoneRow(title: L10n.text("Transactions"), value: String(backup.document.transactions.count), sensitive: false)
          PhoneRow(title: L10n.text("Securities"), value: String(backup.document.securities.count), sensitive: false)
        }
        Text(L10n.text("This replaces the open portfolio. You can undo the restore in History."))
          .font(.subheadline).foregroundStyle(.secondary)
        PhoneAction(title: L10n.text("Restore current portfolio"), symbol: "arrow.counterclockwise") {
          Task {
            if await model.applyBackup(backup), route == .confirmBackup {
              backupToRestore = nil
              path = [.home]
            }
          }
        }.accessibilityIdentifier("phone.backup.apply").disabled(model.session.isSavingPortfolio)
        PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: back)
      }
    case .securityEvents(let id):
      PhoneSecurityEvents(securityID: id, push: push)
    case .securityNote(let id, let index):
      if let security = model.security(id) {
        let original = index.flatMap { index -> SecurityNoteReference? in
          guard let events = security.events, events.indices.contains(index), isEditableSecurityNote(events[index])
          else { return nil }
          return SecurityNoteReference(index: index, event: events[index])
        }
        if index == nil || original != nil {
          PhoneSecurityNote(securityID: id, original: original, stamp: model.stamp, close: closeCurrent)
        } else {
          PhoneEmpty(title: L10n.text("The note has changed or is read-only."), symbol: "note.text")
        }
      }
    case .stockSplit(let id):
      PhoneStockSplit(securityID: id, close: closeCurrent)
    case .quoteHistory(let id):
      PhoneQuoteHistory(securityID: id, push: push)
    case .quoteEditor(let id, let target, let day):
      if let security = model.security(id) {
        let original = target == .latest ? security.latest : security.prices.first { $0.date == day }
        if day == nil || original?.date == day {
          PhoneQuoteEditor(security: security, original: original, target: target, stamp: model.stamp, close: back)
        } else {
          PhoneEmpty(title: L10n.text("The quote has changed. Reopen the editor."), symbol: "calendar")
        }
      }
    case .journal(let scope, let initialDateRange):
      PhoneBookingList(initialScope: scope, initialDateRange: initialDateRange, push: push)
    case .newLedgerBooking(let target):
      PhoneBookingEditor(original: nil, stamp: model.stamp, initialTarget: target, close: closeCurrent)
    case .newContextBooking(let context):
      PhoneBookingEditor(original: nil, stamp: model.stamp,
        defaults: BookingDefaults(model.document, context: context), close: closeCurrent)
    case .booking(let id): PhoneBookingDetail(id: id, push: push, close: closeCurrent)
    case .copyBooking(let copy):
      PhoneBookingEditor(original: nil, stamp: copy.draft.stamp, copyDraft: copy.draft, close: closeCurrent)
    case .editBooking(let id):
      if let id {
        if let transaction = model.document.transactions.first(where: { $0.id == id }) {
          PhoneBookingEditor(original: editableTransaction(transaction, in: model.document), stamp: model.stamp, close: closeCurrent)
        } else { PhoneEmpty(title: L10n.text("Transaction is no longer available"), symbol: "tray") }
      } else { PhoneBookingEditor(original: nil, stamp: model.stamp, close: closeCurrent) }
    case .editEntity(.plan, let id):
      PhonePlanEditor(original: model.document.plans.first { $0.id == id }, stamp: model.stamp,
        close: back, onDelete: { closeDeletedEntity(.plan, id: id) })
    case .newSecurityPlan(let id):
      if model.security(id) != nil {
        PhonePlanEditor(original: nil, stamp: model.stamp,
          launch: SecurityPlanLaunch(securityId: id, project: model.stamp.identity), close: back, onDelete: back)
      }
    case .editEntity(let kind, let id):
      PhoneEntityEditor(kind: kind, id: id, stamp: model.stamp, close: closeCurrent,
        onDelete: { if self.route == route { closeDeletedEntity(kind, id: id) } })
    case .security, .account, .portfolio, .group, .watchlist, .plan:
      PhoneEntityDetail(route: route, push: push,
        importLedger: { beginImport($0, ledger: $1) })
    case .watchlistAll: PhoneWatchlistMembers(list: nil, push: push)
    case .history: PhoneHistory()
    case .marketData: PhoneMarketData(push: push)
    case .indexCurrencyRepair(let id): PhoneIndexCurrencyRepair(securityID: id, close: back)
    case .onboarding: EmptyView() // The tour renders its destination in place.
    case .apiKeys: PhoneAPIKeys()
    case .ppAccount: PhonePPAccount(account: model.ppAccount)
    case .quoteRefresh: PhoneQuoteRefreshPage()
    case .benchmark:
      PhoneBenchmark(selection: $selectedBenchmark, push: push)
    case .riskReturn: PhoneRiskReport(push: push)
    case .trade(let selected): PhoneTradeDetails(selected: selected, push: push)
    case .holdings: PhoneHoldings(push: push)
    case .overviewHoldings: PhoneHoldings(entirePortfolio: true, push: push)
    case .holding(let key, let entirePortfolio): PhoneHoldingDetail(key: key, entirePortfolio: entirePortfolio, push: push)
    case .performanceBreakdown(let page): PhonePerformanceBreakdown(page: page, push: push)
    case .dashboardEditor(let id, let initialWidget):
      PhoneDashboardEditor(original: model.document.dashboards.first { $0.id == id },
        stamp: model.stamp, initialWidget: initialWidget,
        onSave: { selectedDashboard = $0; back() }, close: back)
    case .chartProfiles(let set):
      PhoneChartProfiles(document: model.document, stamp: model.stamp, initialSet: set,
        initialProfileId: set == .performance ? selectedPerformanceProfile : nil,
        onSave: { profile in
          if profile?.set == .performance { selectedPerformanceProfile = profile?.id ?? "" }
          back()
        })
    case .planRun(let id): PhonePlanRun(id: id, close: back)
    case .rebalancing: PhoneRebalancing(initialTaxonomy: selectedTaxonomy, push: push)
    case .taxonomyEditor(let id):
      PhoneTaxonomyEditor(original: model.document.taxonomies.first { $0.id == id },
        stamp: model.stamp, onSave: { id in
          guard self.route == route else { return }
          selectedTaxonomy = id
          closeCurrent()
        }, close: { closeCurrent() })
    case .paymentsMatrix: PhonePayments(push: push, showsMatrix: true)
    }
  }

  private func beginImport(_ kind: PhoneImportKind, ledger: LedgerDetailTarget? = nil) {
    var options = PhoneImportOptions()
    if kind == .positions || kind == .securities { options.decimal = "," }
    if let ledger {
      let launch = BookingImportLaunch(project: model.stamp.identity, target: ledger, format: kind == .pdf ? .pdf : .csv)
      guard let targets = launch.initialTargets(in: model.document, project: model.stamp.identity) else { return }
      options.account = targets.accountId ?? ""
      options.portfolio = targets.portfolioId ?? ""
    }
    contextualLedger = ledger
    importOptions = options
    importKind = kind
    if kind == .xml || kind == .backup { choose(kind) } else { push(.importSetup) }
  }

  private func choose(_ kind: PhoneImportKind, restoreCurrent: Bool = false, replacing entry: RecentPortfolio? = nil,
                      linkFile: Bool = false) {
    importKind = kind
    linksPortfolioFile = linkFile
    restoresCurrentPortfolio = restoreCurrent
    recentToRelocate = entry
    importStamp = model.isReady ? model.stamp : nil
    #if DEBUG && os(iOS)
    // UI tests inject a small, public fixture at the file-picker boundary.
    let process = ProcessInfo.processInfo
    if process.arguments.contains("--phone-test-session"),
       let fixture = process.environment["COCKPIT_TEST_IMPORT_\(kind.rawValue.uppercased())"],
       let ext = kind == .csv ? "csv" : kind == .flex ? "xml" : kind == .pdf ? "pdf" : nil,
       let bytes = kind == .pdf ? Data(base64Encoded: fixture) : Data(fixture.utf8) {
      do {
        let directory = URL.temporaryDirectory.appendingPathComponent("PhoneTest-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Synthetic.\(ext)")
        try bytes.write(to: url, options: .atomic)
        var urls = [url]
        if kind == .pdf, process.environment["COCKPIT_TEST_INCLUDE_INVALID_PDF"] == "1" {
          let invalid = directory.appendingPathComponent("Invalid.pdf")
          try Data("Not a PDF".utf8).write(to: invalid, options: .atomic)
          urls.append(invalid)
        }
        readFiles(.success(urls))
      } catch { model.error = error.localizedDescription }
      return
    }
    #endif
    #if os(iOS)
    if kind == .backup {
      isChoosingBackup = true
      return
    }
    #endif
    isImporting = true
  }

  private func clearFileSelection() {
    importStamp = nil
    recentToRelocate = nil
    restoresCurrentPortfolio = false
    linksPortfolioFile = false
  }

  private func readFiles(_ result: Result<[URL], Error>) {
    defer { clearFileSelection() }
    do {
      let urls = try result.get()
      guard let url = urls.first else { return }
      if let importStamp, !model.session.requireCurrentDocument(importStamp) { return }
      switch importKind {
      case .backup:
        if restoresCurrentPortfolio {
          guard let importStamp else { throw ViewInputError(L10n.text("The database is unavailable.")) }
          model.loadBackupReview(url, expected: importStamp) { backup in
            backupToRestore = backup
            push(.confirmBackup)
          }
        } else if linksPortfolioFile {
          model.openLinkedFile(url, replacing: recentToRelocate)
        } else {
          model.loadBackup(url, replacing: recentToRelocate)
        }
      case .xml:
        model.loadXML(url)
      case .pdf, .csv, .tradeRepublic, .xtb, .flex, .positions, .securities, .quotes:
        model.receiveTransactions(urls, kind: importKind, options: importOptions)
      }
    } catch let error as CocoaError where error.code == .userCancelled {
      return
    } catch { model.error = error.localizedDescription }
  }

  private func export(_ kind: PhoneExportKind) {
    do {
      guard model.isReady, exportRequest == nil else { return }
      exportedFilename = nil
      let data: Data
      switch kind {
      case .xml: data = try Data(exportPortfolioXML(model.document).utf8)
      case .csv: data = Data(exportCSV(model.document).utf8)
      case .backup:
        guard let backup = model.session.prepareBackup() else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(kind.name)
        try backup.write(to: file)
        data = try Data(contentsOf: file)
      }
      exportRequest = PhoneExportRequest(kind: kind, document: PhoneExport(data))
    } catch let failure as PlanScheduleXMLExportError {
      model.error = L10n.text("PP XML cannot preserve the open and booked months of %@. Save a Cockpit backup instead.", failure.planName)
    } catch { model.error = error.localizedDescription }
  }
}

enum PhonePreviewSheet: Equatable, Sendable {
  case allocationScope, tradeFilters, planMonth, quoteSources
}

private enum PhonePreviewSheetKey: EnvironmentKey {
  static let defaultValue: PhonePreviewSheet? = nil
}

extension EnvironmentValues {
  var phonePreviewSheet: PhonePreviewSheet? {
    get { self[PhonePreviewSheetKey.self] }
    set { self[PhonePreviewSheetKey.self] = newValue }
  }
}
