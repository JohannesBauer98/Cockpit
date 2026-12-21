import AppContracts
import AppPresentation
import AppSession
import BookingsState
import Combine
import Foundation
import ImportsState
import MarketDataState
import PlanningState
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor final class PhoneModel: ObservableObject, DocumentSessionDelegate {
  let session: DocumentSession
  let bookings = BookingsStore()
  let imports = ImportStore()
  let planning = PlanningStore()
  let sampleURL: URL?
  private let preview: Bool
  let showsPreviewHoldings: Bool
  let showsPreviewSecuritySelection: Bool
  private let reportPreferences: UserDefaults?
  private enum ReportPreference {
    static let period = "phone.report.period"
    static let customStart = "phone.report.customStart"
    static let customEnd = "phone.report.customEnd"
  }
  private var subscription: AnyCancellable?
  private var reportTask: Task<Void, Never>?
  private var providerTask: Task<Void, Never>?
  private(set) var quoteTask: Task<Void, Never>?
  private var dividendTask: Task<Void, Never>?
  let dividendDownloads: DividendDownloads
  let securitySearch: @Sendable (String, String, String?) async throws -> SecuritySearchResponse
  private let quoteDownloads: QuoteDownloads
  private let downloadRates: @MainActor () async throws -> [ExchangeRate]
  let ppAccount: PhonePPAccountSession
  private var importTask: Task<Void, Never>?
  private var completedHome: HomeQuery?
  private struct HomeQuery: Equatable {
    let stamp: DocumentStamp
    let options: OverviewOptions
  }
  private var currentReport = UUID()

  @Published var error: String?
  enum FileLoad {
    case portfolio, importFile

    var title: String {
      L10n.text(self == .portfolio ? "Opening portfolio…" : "Reading import file…")
    }
  }

  @Published private(set) var fileLoad: FileLoad?
  @Published var status = ""
  @Published var overview: Overview?
  @Published private(set) var homeOverview: Overview?
  @Published private(set) var homeReportError: String?
  @Published var reportError: String?
  @Published var reporting = false
  @Published var updating = false
  @Published private(set) var quoteUpdating = false
  @Published private(set) var quoteProgress = 0
  @Published private(set) var quoteTotal = 0
  @Published private var quoteNotices: [QuoteWarning] = []
  var quoteWarnings: [String] { visibleQuoteWarnings(quoteNotices, for: document.securities) }
  @Published private(set) var quoteStatus: String?
  private(set) var quoteSecurityIDs: Set<String> = []
  @Published private(set) var dividendUpdating = false
  @Published private(set) var dividendProgress = 0
  @Published private(set) var dividendTotal = 0
  @Published private(set) var dividendWarnings: [String] = []
  @Published private(set) var dividendStatus: String?
  @Published var analyzing = false
  @Published var period: ReportPeriod {
    didSet {
      reportPreferences?.set(period.rawValue, forKey: ReportPreference.period)
      saveCustomPeriod()
      refresh()
    }
  }
  @Published var valuationDate: Date {
    didSet {
      if customStartDate > valuationDate { customStartDate = valuationDate }
      saveCustomPeriod()
      refresh()
    }
  }
  @Published var customStartDate: Date {
    didSet {
      if period == .custom { saveCustomPeriod(); refresh() }
    }
  }
  @Published var costMethod = "fifo" { didSet { refresh() } }
  @Published var reportScopeSelection: ReportScopeSelection = .client { didSet { refresh() } }
  @Published var xmlRequest: DocumentSession.XMLImportRequest?
  @Published var importReview: PhoneImportReview?
  @Published var flexDraft: PhoneFlexDraft?
  @Published var hidden = false

  @Published var marketDataActivity = MarketDataActivity()
  @Published var marketDataFreshness: MarketDataFreshness?
  var selectedPortfolioId: String?
  var selection: AppSection = .overview
  var cancelDocumentOperations: (() -> Void)? { { [weak self] in
    self?.reportTask?.cancel()
    self?.providerTask?.cancel()
    self?.quoteTask?.cancel()
    self?.quoteUpdating = false
    self?.quoteProgress = 0
    self?.quoteTotal = 0
    self?.quoteNotices = []
    self?.quoteStatus = nil
    self?.quoteSecurityIDs = []
    self?.dividendTask?.cancel()
    self?.dividendUpdating = false
    self?.dividendWarnings = []
    self?.dividendStatus = nil
    self?.importTask?.cancel()
    self?.updating = false
    self?.analyzing = false
    self?.xmlRequest = nil
    self?.importReview = nil
    self?.flexDraft = nil
  } }

  init(directory: URL, sampleURL: URL?, preview: Bool = false, showsPreviewHoldings: Bool = false,
       showsPreviewSecuritySelection: Bool = false, reportPreferences: UserDefaults? = .standard,
       quoteDownloads: QuoteDownloads = QuoteDownloads(), valuationDate initialDate: Date? = nil,
       securitySearch: @escaping @Sendable (String, String, String?) async throws -> SecuritySearchResponse = {
         try await searchSecuritiesResponse(query: $0, provider: $1, apiKey: $2)
       },
       dividendDownloads: DividendDownloads = DividendDownloads(), ppAccount: PhonePPAccountSession? = nil,
       downloadRates: @escaping @MainActor () async throws -> [ExchangeRate] = { try await downloadECBRates() }) {
    self.dividendDownloads = dividendDownloads
    self.quoteDownloads = quoteDownloads
    self.securitySearch = securitySearch
    self.downloadRates = downloadRates
    self.ppAccount = ppAccount ?? PhonePPAccountSession(preview: preview)
    self.sampleURL = sampleURL
    self.preview = preview
    self.showsPreviewHoldings = showsPreviewHoldings
    self.showsPreviewSecuritySelection = showsPreviewSecuritySelection
    let preferences = preview ? nil : reportPreferences
    self.reportPreferences = preferences
    let today = initialDate ?? (preview ? (WorkbenchFormat.day("2025-06-30") ?? Date()) : Date())
    let savedPeriod = preferences?.string(forKey: ReportPreference.period).flatMap(ReportPeriod.init(rawValue:)) ?? .defaultReportingPeriod
    let custom = savedPeriod == .custom
    let savedEnd = custom ? preferences?.object(forKey: ReportPreference.customEnd) as? Date : nil
    let savedStart = custom ? preferences?.object(forKey: ReportPreference.customStart) as? Date : nil
    let end = savedEnd ?? today
    period = savedPeriod
    valuationDate = end
    let start = savedStart ?? Calendar.current.date(byAdding: .year, value: -1, to: end) ?? end
    customStartDate = min(start, end)
    session = DocumentSession(dataDirectory: directory, catalogDefaults: nil, runBackgroundWork: !preview)
    session.model = self
    session.didActivate = { [weak self] in self?.updateQuotesAfterOpening() }
    bookings.model = session
    imports.model = session
    planning.model = session
    subscription = session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
  }

  private func saveCustomPeriod() {
    guard period == .custom else { return }
    reportPreferences?.set(min(customStartDate, valuationDate), forKey: ReportPreference.customStart)
    reportPreferences?.set(valuationDate, forKey: ReportPreference.customEnd)
  }

  var document: PortfolioDocument { session.document }
  var stamp: DocumentStamp { DocumentStamp(session) }
  var activeReportScopeTitle: String? {
    guard reportScopeSelection != .client else { return nil }
    return reportScopeSelection.title(in: document)
  }

  var options: OverviewOptions {
    // Report calculations use the preceding close as the baseline.
    let start = period == .custom
      ? WorkbenchFormat.calendar.date(byAdding: .day, value: -1, to: customStartDate)
      : period.startDate(ending: valuationDate)
    return OverviewOptions(
      date: WorkbenchFormat.iso(valuationDate), from: start.map(WorkbenchFormat.iso),
      costMethod: costMethod)
  }
  var isReady: Bool { session.databaseReady }
  var isPreview: Bool { preview }

  func startPlanClock() { planning.startPlanClock() }
  func stopPlanClock() { planning.stopPlanClock() }
  func runDuePlans() { Task { await planning.runDuePlans() } }
  func confirmLeavingDatabase() -> Bool { session.pendingImportDrafts.isEmpty }
  func saveMarketDataActivity() {
    guard let url = session.activeDatabaseURL else { return }
    try? marketDataActivity.save(database: url, directory: session.dataDirectory)
  }
  func refreshMarketData() {
    guard !preview, isReady, !quoteUpdating, !updating else { return }
    let identity = stamp.identity
    let securities = document.securities.filter { $0.retired != true && hasQuoteSource($0) }
    let needsRates = marketDataFreshness?.exchangeRates.isEmpty == false
    if !securities.isEmpty { updateQuotes(securities, mode: .both, automatic: true) }
    if needsRates { updateRates(after: quoteTask, identity: identity) }
  }

  private func updateRates(after quotes: Task<Void, Never>?, identity: UUID) {
    Task { [weak self] in
      await quotes?.value
      guard let self, isReady, stamp.identity == identity else { return }
      updateExchangeRates()
    }
  }

  func previewIndexCurrencyRepair(security: Security, treatment: IndexQuoteTreatment,
                                  expected: DocumentStamp) async throws -> PortfolioDocument {
    let original = document
    let today = quoteDownloads.today()
    var historical: QuoteResult?
    var latest: LatestQuote?
    if treatment == .reload {
      var source = security
      source.currency = "USD"
      historical = try await quoteDownloads.historical(source, security.prices.map(\.date).min() ?? "2000-01-01", nil, nil)
      try Task.checkCancellation()
      latest = try await quoteDownloads.latest(source, nil, nil)
    }
    try Task.checkCancellation()
    guard expected == stamp else {
      throw ViewInputError(L10n.text("The portfolio changed. Close the correction and create a new preview."))
    }
    return try repairingYahooIndexCurrency(in: original, securityId: security.id, treatment: treatment,
      history: historical, latest: latest, asOf: today)
  }

  func applyIndexCurrencyRepair(_ candidate: PortfolioDocument, expected: DocumentStamp) async throws -> Bool {
    guard session.requireCurrentDocument(expected), !session.isSavingPortfolio else { return false }
    guard let database = session.activeDatabaseURL, let backup = session.prepareBackup() else {
      throw ViewInputError(L10n.text("The database backup could not be created. No changes were saved."))
    }
    let directory = database.deletingLastPathComponent().appendingPathComponent("Backups")
    try await calculateReport {
      try validatePortfolioXMLMutation(candidate)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    try await backup.writeInBackground(to: directory.appendingPathComponent("IndexCurrency-" + UUID().uuidString + ".sqlite"))
    try Task.checkCancellation()
    guard session.requireCurrentDocument(expected) else { return false }
    let affected = Set(document.securities.filter { canRepairYahooIndexCurrency($0, in: document) }.map(\.id))
    let needsRates = document.baseCurrency != "USD"
    let title = L10n.text("Index quote currency corrected to USD")
    guard await session.saveDocumentInBackground(candidate, description: title, statusMessage: title,
      expected: expected) else { return false }
    updateQuotes(document.securities.filter { affected.contains($0.id) }, mode: .both)
    if needsRates { updateRates(after: quoteTask, identity: expected.identity) }
    return true
  }

  func updateExchangeRates() {
    guard !preview, isReady, !updating else { return }
    let expected = stamp
    updating = true
    providerTask = Task {
      defer { if !Task.isCancelled { updating = false } }
      do {
        let downloaded = try await downloadRates()
        try Task.checkCancellation()
        guard session.requireCurrentDocument(expected) else { return }
        let additions = missingExchangeRates(downloaded, from: document.exchangeRates)
        var saved = true
        if !additions.isEmpty {
          let message = L10n.text("Exchange rates updated")
          saved = await session.updateDocumentInBackground(message, statusMessage: message) { document in
            document.exchangeRates = (document.exchangeRates ?? []) + additions
          }
        }
        guard stamp.identity == expected.identity else { return }
        marketDataActivity.exchangeRates.finish(
          at: Date(), succeeded: saved, changed: saved && !additions.isEmpty)
        saveMarketDataActivity()
      } catch {
        guard !Task.isCancelled, stamp.identity == expected.identity else { return }
        marketDataActivity.exchangeRates.finish(at: Date(), succeeded: false, changed: false)
        saveMarketDataActivity()
        self.error = error.localizedDescription
      }
    }
  }

  private func updateQuotesAfterOpening() {
    guard !preview, isReady else { return }
    let active = document.securities.filter { $0.retired != true }
    let eligible = active.filter { hasQuoteSource($0) }
    if eligible.isEmpty {
      quoteSecurityIDs = Set(active.map(\.id))
      quoteNotices = quoteFreshnessWarnings(active, asOf: quoteDownloads.today())
    } else {
      updateQuotes(eligible, mode: .both, automatic: true)
    }
  }

  func updateQuotes(_ securities: [Security], mode: QuoteUpdateMode, automatic: Bool = false) {
    guard !preview, isReady, !quoteUpdating else { return }
    let ids = Set(securities.map(\.id))
    let selected = document.securities.filter { ids.contains($0.id) && hasQuoteSource($0, mode: mode) }
    guard !selected.isEmpty else {
      error = L10n.text("None of the selected securities has a matching quote source.")
      return
    }
    let expected = stamp
    let today = quoteDownloads.today()
    quoteUpdating = true
    quoteProgress = 0
    quoteTotal = selected.count
    quoteNotices = []
    quoteStatus = nil
    quoteSecurityIDs = Set((automatic ? document.securities : selected).map(\.id))
    let interrupted = QuoteWarning(
      L10n.text("The portfolio changed during quote retrieval. Please retry the update."),
      securityIDs: Set(selected.map(\.id)))
    quoteTask = Task {
      defer { if stamp.identity == expected.identity { quoteUpdating = false } }
      do {
        let batch = try await QuoteUpdateBatch.download(
          selected, mode: mode, asOf: today, using: quoteDownloads, ppAuthentication: ppAccount.authentication,
          automatic: automatic, isCurrent: { stamp == expected },
          didFinish: { quoteProgress += 1 })
        guard expected == stamp else {
          if expected.identity == stamp.identity { quoteNotices = [interrupted] }
          return
        }
        let input = document
        let merged = try await calculateReport { batch.merged(into: input, asOf: today) }
        guard expected == stamp else {
          if expected.identity == stamp.identity { quoteNotices = [interrupted] }
          return
        }
        var warnings = merged.warnings
        var saved = true
        if merged.accepted.isEmpty {
          quoteStatus = L10n.text("No new quotes saved")
        } else {
          let message = L10n.text(
            "Quotes saved for %3$@ securities: %1$@ historical, %2$@ latest",
            String(merged.historyCount), String(merged.latestCount), String(merged.accepted.count))
          saved = await session.saveDocumentInBackground(merged.document, description: message,
            statusMessage: message, expected: expected)
          guard stamp.identity == expected.identity else { return }
          if saved {
            quoteStatus = message
          } else {
            warnings.append(QuoteWarning(
              L10n.text("The downloaded quotes could not be saved. Please retry the update."), securityIDs: merged.accepted))
          }
        }
        let freshness = automatic ? document.securities : selected.compactMap { security($0.id) }
        quoteNotices = warnings + quoteFreshnessWarnings(freshness, asOf: today)
        marketDataActivity.quotes.finish(at: Date(), succeeded: saved && warnings.isEmpty,
          changed: saved && !merged.accepted.isEmpty, failedSecurityIDs: Set(warnings.flatMap(\.securityIDs)))
        saveMarketDataActivity()
      } catch {
        if stamp.identity == expected.identity {
          if !Task.isCancelled && stamp != expected { quoteNotices = [interrupted] }
          else { quoteStatus = L10n.text("Quote retrieval canceled") }
        }
      }
    }
  }

  func cancelQuoteUpdate() { quoteTask?.cancel() }

  func updateDividends(securityIDs: Set<String>? = nil) {
    guard !preview, isReady, !dividendUpdating else { return }
    let securities = document.securities.filter { security in
      (securityIDs?.contains(security.id) ?? (security.retired != true))
        && canRequestDividendEvents(for: security)
    }
    guard !securities.isEmpty else {
      error = L10n.text("None of the selected securities has a valid ISIN.")
      return
    }
    let key: String
    do {
      guard let saved = try dividendDownloads.readKey(), !saved.isEmpty else {
        error = L10n.text("Enter a DivvyDiary API key in Settings.")
        return
      }
      key = saved
    } catch { self.error = error.localizedDescription; return }
    let identity = stamp.identity
    dividendUpdating = true
    dividendProgress = 0
    dividendTotal = securities.count
    dividendWarnings = []
    dividendStatus = nil
    dividendTask = Task {
      defer { if stamp.identity == identity { dividendUpdating = false } }
      do {
        let batch = try await DividendUpdateBatch.download(
          securities, key: key, using: dividendDownloads,
          isCurrent: { stamp.identity == identity }, didFinish: { dividendProgress += 1 })
        let expected = stamp
        let input = document
        let merged = try await calculateReport { batch.merged(into: input) }
        guard stamp.identity == identity else { return }
        dividendWarnings = merged.warnings
        guard merged.accepted > 0 else {
          dividendStatus = L10n.text("No dividend events changed")
          return
        }
        try await calculateReport { try validatePortfolioXMLMutation(merged.document) }
        try Task.checkCancellation()
        guard stamp.identity == identity else { return }
        guard stamp == expected else {
          error = L10n.text("The portfolio changed during validation. Please retrieve the dividend events again.")
          return
        }
        if await session.saveDocumentInBackground(merged.document, description: merged.status,
          statusMessage: merged.status, expected: expected), stamp.identity == identity {
          dividendStatus = merged.status
        }
      } catch is CancellationError {
        if stamp.identity == identity { dividendStatus = L10n.text("Dividend retrieval canceled") }
      } catch {
        if stamp.identity == identity { self.error = error.localizedDescription }
      }
    }
  }

  func cancelDividendUpdate() { dividendTask?.cancel() }

  func refresh() {
    reportTask?.cancel()
    reportError = nil
    marketDataFreshness = nil
    guard isReady else {
      completedHome = nil; homeOverview = nil; homeReportError = nil
      reporting = false; overview = nil
      return
    }
    let input = document, scope = reportScopeSelection, options = options
    let homeQuery = HomeQuery(stamp: stamp, options: options)
    let cachedHome = completedHome == homeQuery ? homeOverview : nil
    if cachedHome == nil { homeOverview = nil; homeReportError = nil }
    let today = preview ? options.date : quoteDownloads.today()
    let compute: @Sendable () -> (Result<Overview, Error>, Result<Overview, Error>, MarketDataFreshness?) = {
      let home = cachedHome.map(Result.success) ?? Result { try Self.rankedOverview(input, scope: .client, options: options) }
      let report = scope == .client ? home : Result { try Self.rankedOverview(input, scope: scope, options: options) }
      let freshness = try? calculateMarketDataFreshness(input, overview: home.get(), today: today)
      return (home, report, freshness)
    }
    if preview {
      applyOverview(compute(), homeQuery: homeQuery)
      return
    }
    let request = UUID()
    currentReport = request
    let expected = stamp
    reporting = true
    overview = nil
    reportTask = Task { [weak self] in
      let worker = Task.detached(priority: .userInitiated, operation: compute)
      let result = await withTaskCancellationHandler {
        await worker.value
      } onCancel: { worker.cancel() }
      guard let self, !Task.isCancelled, currentReport == request, isReady, stamp == expected else { return }
      reporting = false
      applyOverview(result, homeQuery: homeQuery)
    }
  }

  nonisolated private static func rankedOverview(
    _ document: PortfolioDocument, scope: ReportScopeSelection, options: OverviewOptions
  ) throws -> Overview {
    let context = try scope.prepare(in: document, options: options)
    return phoneOverviewWithRankedHoldings(try calculateScopedOverview(context), document: context.document)
  }

  private func applyOverview(
    _ values: (Result<Overview, Error>, Result<Overview, Error>, MarketDataFreshness?), homeQuery: HomeQuery
  ) {
    completedHome = homeQuery
    homeOverview = try? values.0.get()
    if case .failure(let error) = values.0 { homeReportError = error.localizedDescription }
    marketDataFreshness = values.2
    switch values.1 {
    case .success(let value): overview = value
    case .failure(let error): overview = nil; reportError = error.localizedDescription
    }
  }

  private var didStart = false

  func start(openExampleIfEmpty: Bool = false) {
    guard !didStart else { return }
    didStart = true
    guard !isPreview, !isReady, fileLoad == nil else { return }
    // Recovery entries can appear first without ever having been opened.
    if let latest = session.recentPortfolios.filter({ $0.lastOpenedAt != nil })
      .max(by: { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }) {
      openRecent(latest)
    } else if openExampleIfEmpty {
      loadSample()
    }
  }

  func openRecent(_ entry: RecentPortfolio) {
    if let bookmark = entry.linkedBookmark {
      if session.activeDatabaseURL != entry.url { openLinkedFile(entry.url, bookmark: bookmark, replacing: entry) }
      return
    }
    if let active = session.activeDatabaseURL, PortfolioStore.refersToSameFile(active, entry.url) {
      Task { await session.openDatabase(entry.url) }
      return
    }
    guard canReplaceSession() else { return }
    withFileLoad(.portfolio) {
      let identity = self.session.documentIdentity
      let prepared = try await DocumentSession.prepareDatabaseOpen(entry.url)
      guard self.canFinishOpening(identity) else { return }
      self.session.activatePreparedDatabase(prepared, replacing: nil)
    }
  }

  func openLinkedFile(_ url: URL, bookmark: Data? = nil, replacing entry: RecentPortfolio? = nil) {
    withFileLoad(.portfolio) {
      try await self.session.openLinkedDatabase(url, bookmark: bookmark, replacing: entry)
    }
  }

  private func withFileLoad(_ kind: FileLoad, operation: @escaping @MainActor () async throws -> Void) {
    guard fileLoad == nil else { return }
    fileLoad = kind
    error = nil
    Task {
      defer { fileLoad = nil }
      do {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--phone-test-observe-file-loading") {
          try await Task.sleep(for: .seconds(2))
        }
        #endif
        try await operation()
      } catch { self.error = error.localizedDescription }
    }
  }

  private func canFinishOpening(_ identity: UUID) -> Bool {
    guard session.documentIdentity == identity else {
      error = L10n.text("The portfolio changed while you were choosing a file or confirming the action. Please start again.")
      return false
    }
    return canReplaceSession()
  }

  func create(_ name: String) {
    guard fileLoad == nil, canReplaceSession() else { return }
    let expected = stamp
    do {
      let url = try newPortfolioURL(name)
      Task {
        guard stamp == expected else { return }
        await session.createDatabase(url)
      }
    } catch { self.error = error.localizedDescription }
  }

  private func newPortfolioURL(_ name: String) throws -> URL {
    let name = try WorkbenchFormat.validatedName(name)
    let safeName = name.replacingOccurrences(of: "/", with: "∕")
    let folder = session.dataDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    return folder.appendingPathComponent(safeName).appendingPathExtension("sqlite")
  }

  func loadSample() {
    guard let sampleURL, canReplaceSession() else { return }
    withFileLoad(.portfolio) {
      await self.session.createDatabase(try self.newPortfolioURL(L10n.text("Example portfolio")))
      guard self.isReady, self.error == nil else { return }
      try await self.loadXMLRequest(sampleURL)
    }
  }

  func loadBackup(_ source: URL, replacing entry: RecentPortfolio? = nil) {
    guard canReplaceSession() else { return }
    withFileLoad(.portfolio) {
      let identity = self.session.documentIdentity
      let folder = self.session.dataDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
      let url = folder.appendingPathComponent(source.lastPathComponent)
      var accepted = false
      defer { if !accepted { try? FileManager.default.removeItem(at: folder) } }
      let prepared = try await DocumentSession.prepareDatabaseOpen(url) { checkCancellation in
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        try Self.copyStandaloneBackup(from: source, to: url, checkCancellation: checkCancellation)
      }
      guard self.canFinishOpening(identity) else { return }
      self.session.activatePreparedDatabase(prepared, replacing: entry)
      accepted = true
    }
  }

  private nonisolated static func copyStandaloneBackup(
    from source: URL, to url: URL,
    checkCancellation: PortfolioFileCopy.CancellationCheck = { try Task.checkCancellation() }
  ) throws {
    try validateStandaloneHeader(source)
    do {
      _ = try PortfolioFileCopy.copy(from: source, to: url, checkCancellation: checkCancellation)
      try validateStandaloneHeader(url)
      try checkCancellation()
      _ = try PortfolioStore.readBackup(url)
      try checkCancellation()
    } catch {
      try? FileManager.default.removeItem(at: url)
      throw error
    }
  }

  #if DEBUG
  func prepareLinkedConflictFixture() {
    withFileLoad(.portfolio) {
      let source = self.session.dataDirectory.appendingPathComponent("Shared.sqlite")
      let account = Account(id: "cash", name: "Synthetisches Konto", currency: "EUR")
      var document = PortfolioDocument(accounts: [account])
      try PortfolioStore.createNew(source).save(document, name: "Shared", recordHistory: false)
      try await self.session.openLinkedDatabase(source)
      // Another writer changes the source after the iPhone took its working copy.
      document.transactions = [PortfolioCore.Transaction(id: "external", ownerType: "account", ownerId: account.id,
        type: "DEPOSIT", date: "2025-06-26", amount: "32.19", currency: "EUR", shares: "0")]
      try PortfolioStore.openExisting(source).save(document, name: "Shared")
    }
  }

  func openSample() {
    guard let sampleURL else { return }
    do { session.createPreviewDatabase(try newPortfolioURL(L10n.text("Example portfolio"))) }
    catch { self.error = error.localizedDescription }
    guard isReady, error == nil else { return }
    receiveXML(sampleURL)
  }

  func openBackup(_ source: URL) throws {
    guard canReplaceSession() else { return }
    let folder = session.dataDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let url = folder.appendingPathComponent(source.lastPathComponent)
    defer {
      if session.activeDatabaseURL != url.standardizedFileURL { try? FileManager.default.removeItem(at: folder) }
    }
    try Self.copyStandaloneBackup(from: source, to: url)
    session.openPreviewDatabase(url)
  }
  #endif

  struct BackupRestoreRequest {
    let expected: DocumentStamp
    let filename: String
    let name: String
    let document: PortfolioDocument
  }

  func loadBackupReview(
    _ url: URL, expected: DocumentStamp, show: @escaping @MainActor (BackupRestoreRequest) -> Void
  ) {
    guard canReplaceSession(), session.requireCurrentDocument(expected) else { return }
    withFileLoad(.importFile) {
      let backup = try await Task.detached(priority: .userInitiated) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        try Self.validateStandaloneHeader(url)
        return try PortfolioStore.readBackup(url)
      }.value
      guard self.session.requireCurrentDocument(expected), self.canReplaceSession() else { return }
      show(BackupRestoreRequest(expected: expected, filename: url.lastPathComponent,
        name: backup.name, document: backup.document))
    }
  }

  func applyBackup(_ request: BackupRestoreRequest) async -> Bool {
    guard canReplaceSession(), await session.commitReplacementInBackground(request.document, name: request.name,
      description: "Datenbanksicherung wiederhergestellt", expected: request.expected)
    else { return false }
    status = L10n.text("Backup restored")
    return true
  }

  private nonisolated static func validateStandaloneHeader(_ url: URL) throws {
    // Exported Cockpit backups use rollback journaling. A WAL database copied
    // from a live document could be missing changes in its sidecar.
    let header = try FileHandle(forReadingFrom: url)
    defer { try? header.close() }
    let bytes = try header.read(upToCount: 20) ?? Data()
    guard bytes.count == 20, bytes.starts(with: "SQLite format 3\0".utf8),
      bytes[18] == 1, bytes[19] == 1 else {
      throw ViewInputError(L10n.text("Choose a standalone backup exported by Cockpit."))
    }
  }

  private func canReplaceSession() -> Bool {
    guard session.requireLinkedWriteFinished() else { return false }
    guard confirmLeavingDatabase() else {
      error = L10n.text("Close the import preview before switching portfolios.")
      return false
    }
    return true
  }

  func loadXML(_ url: URL) {
    withFileLoad(.importFile) { try await self.loadXMLRequest(url) }
  }

  private func loadXMLRequest(_ url: URL) async throws {
    let request = try await session.prepareXMLImportInBackground(url)
    guard session.requireCurrentDocument(request.expected) else { return }
    if request.replacesData { xmlRequest = request }
    else { await session.applyXMLImportInBackground(request) }
  }

  #if DEBUG
  func receiveXML(_ url: URL) {
    do { acceptXMLRequest(try session.prepareXMLImport(url)) }
    catch { self.error = error.localizedDescription }
  }
  private func acceptXMLRequest(_ request: DocumentSession.XMLImportRequest) {
    if request.replacesData { xmlRequest = request }
    else { session.applyXMLImport(request) }
  }
  #endif

  private enum ImportPreparation: Sendable {
    case review(PhoneImportReview)
    case flex(PhoneFlexDraft)
  }

  func receiveTransactions(_ urls: [URL], kind: PhoneImportKind, options: PhoneImportOptions) {
    prepareImport { input, expected in
      if kind == .flex {
        guard let url = urls.first else { throw CancellationError() }
        return .flex(try PhoneFlexDraft(url: url, stamp: expected))
      }
      return .review(try PhoneImportReview.load(urls, kind: kind, options: options, stamp: expected, document: input))
    }
  }

  func previewFlex(options: PhoneImportOptions, mapping: [String: PhoneFlexTarget]) {
    guard let draft = flexDraft, session.requireCurrentDocument(draft.stamp) else { return }
    prepareImport { input, _ in
      .review(try draft.review(options: options, mapping: mapping, in: input))
    }
  }

  private func prepareImport(
    _ work: @escaping @Sendable (PortfolioDocument, DocumentStamp) throws -> ImportPreparation
  ) {
    guard isReady, !analyzing else { return }
    let input = document
    let expected = stamp
    analyzing = true
    importTask = Task { [weak self] in
      let worker = Task.detached(priority: .userInitiated) { try work(input, expected) }
      let result = await withTaskCancellationHandler {
        await worker.result
      } onCancel: { worker.cancel() }
      guard let self, !Task.isCancelled else { return }
      analyzing = false
      importTask = nil
      guard isReady, session.requireCurrentDocument(expected) else { return }
      switch result {
      case .success(.review(let review)): importReview = review
      case .success(.flex(let draft)): flexDraft = draft
      case .failure(let error) where error is CancellationError: break
      case .failure(let error): self.error = error.localizedDescription
      }
    }
  }

  func cancelImport(keepingFlex: Bool = false) {
    importTask?.cancel()
    importTask = nil
    analyzing = false
    importReview = nil
    if !keepingFlex { flexDraft = nil }
    xmlRequest = nil
  }

  func security(_ id: String?) -> Security? { document.securities.first { $0.id == id } }
  func owner(_ transaction: PortfolioCore.Transaction) -> String {
    transaction.ownerType == "account"
      ? document.accounts.first { $0.id == transaction.ownerId }?.name ?? "—"
      : document.portfolios.first { $0.id == transaction.ownerId }?.name ?? "—"
  }
}
