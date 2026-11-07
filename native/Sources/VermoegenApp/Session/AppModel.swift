import AppKit
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import SwiftUI
import UniformTypeIdentifiers

enum QuoteUpdateMode { case historical, latest, both }

@MainActor final class AppModel: ObservableObject {
  @Published var document = PortfolioDocument()
  @Published var overview: Overview?
  @Published private(set) var marketDataFreshness: MarketDataFreshness?
  @Published private(set) var marketDataActivity = MarketDataActivity()
  @Published var selection: AppSection = .overview {
    didSet {
      if reportScopeSelection != .client && (oldValue == .overview) != (selection == .overview) {
        refresh()
      }
    }
  }
  @Published var error: String?
  @Published var busy = false
  @Published var status = L10n.text("No portfolio open")
  @Published var valuationDate = Date() {
    didSet {
      if customStartDate > valuationDate { customStartDate = valuationDate }
      refresh()
    }
  }
  @Published var customStartDate = Calendar.current.date(
    from: Calendar.current.dateComponents([.year], from: Date()))!
  {
    didSet { refresh() }
  }
  @Published var period: ReportPeriod = .year { didSet { refresh() } }
  @Published var reportScopeSelection: ReportScopeSelection = .client { didSet { refresh() } }
  var selectedPortfolioId: String? {
    get {
      if case .portfolio(let id) = reportScopeSelection { return id }
      return nil
    }
    set { reportScopeSelection = newValue.map(ReportScopeSelection.portfolio) ?? .client }
  }
  var reportScopeTitle: String { reportScopeSelection.title(in: document) }
  func preparedReport(options override: OverviewOptions? = nil) throws -> PortfolioReportContext {
    try reportScopeSelection.prepare(in: document, options: override ?? options)
  }
  @Published var costMethod = UserDefaults.standard.string(forKey: "costMethod") ?? "fifo" {
    didSet {
      UserDefaults.standard.set(costMethod, forKey: "costMethod")
      refresh()
    }
  }
  @Published private(set) var projectName = ""
  @Published private(set) var documentIdentity = UUID()
  @Published private(set) var activeDatabaseURL: URL?
  @Published private(set) var databaseReady = false
  @Published private(set) var recentPortfolios: [RecentPortfolio] = []
  @Published var history: [HistoryEntry] = []
  @Published var redoAvailable = false
  @Published var quoteWarnings: [String] = []
  @Published var quoteUpdating = false
  @Published var quoteProgress = 0
  @Published var quoteTotal = 0
  @Published var configuredQuoteProviders: Set<String> = []
  private var quoteTask: Task<Void, Never>?
  @Published var dividendUpdating = false
  @Published var dividendProgress = 0
  @Published var dividendTotal = 0
  @Published var dividendWarnings: [String] = []
  private var dividendTask: Task<Void, Never>?
  private var exchangeRateTask: Task<Void, Never>?
  @Published private(set) var exchangeRatesUpdating = false
  @Published var ppSignedIn = false
  @Published var ppSigningIn = false
  private let ppAuthentication = PPAuthentication()
  private var ppLoginTask: Task<Void, Never>?
  private var store: PortfolioStore?
  private var revision: Int64 = 0
  private var calculation: Task<Void, Never>?
  private var planClock: Task<Void, Never>?
  private let dataDirectory: URL
  private let catalog: PortfolioCatalog?
  private let runBackgroundWork: Bool
  private var pendingImportDrafts: Set<UUID> = []
  private var confirmingDatabaseExit = false
  weak var portfolioWindow: NSWindow?

  /// An explicitly supplied workspace keeps integration checks away from credentials,
  /// remembered user paths and scheduled background work.
  init(store: PortfolioStore) {
    dataDirectory = store.url.deletingLastPathComponent()
    activeDatabaseURL = store.url
    catalog = nil
    runBackgroundWork = false
    self.store = store
    marketDataActivity = MarketDataActivity.load(database: store.url, directory: dataDirectory)
    _ = reload()
  }

  convenience init() {
    if let path = ProcessInfo.processInfo.environment["VERMOEGEN_DATA_DIR"] ?? Bundle.main.object(
      forInfoDictionaryKey: "VermoegenDataDirectory") as? String
    {
      self.init(dataDirectory: URL(fileURLWithPath: path, isDirectory: true), catalogDefaults: nil)
    } else {
      let directory = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
          "Vermoegen", isDirectory: true)
      self.init(dataDirectory: directory, catalogDefaults: .standard, runBackgroundWork: true)
    }
  }

  init(dataDirectory: URL, catalogDefaults: UserDefaults?, runBackgroundWork: Bool = false) {
    self.dataDirectory = dataDirectory
    let catalog = PortfolioCatalog(directory: dataDirectory, defaults: catalogDefaults)
    self.catalog = catalog
    self.runBackgroundWork = runBackgroundWork
    recentPortfolios = catalog.load()
    if runBackgroundWork {
      ppSignedIn = ppAuthentication.hasSession
      configuredQuoteProviders = Set(
        QuoteAPIProvider.allCases.filter(QuoteAPIKeyStore.contains).map(\.rawValue))
    }
  }
  static func day(_ value: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: value)
  }
  var options: OverviewOptions {
    let start =
      period == .custom
      ? Calendar.current.date(byAdding: .day, value: -1, to: customStartDate)
      : period.startDate(ending: valuationDate)
    return OverviewOptions(
      date: Self.day(valuationDate), from: start.map(Self.day),
      costMethod: costMethod)
  }
  var documentRevision: Int64 { revision }
  private func cancelDocumentWork() {
    documentIdentity = UUID()
    pendingImportDrafts.removeAll()
    quoteTask?.cancel()
    quoteTask = nil
    quoteUpdating = false
    quoteWarnings = []
    quoteProgress = 0
    quoteTotal = 0
    marketDataFreshness = nil
    marketDataActivity = MarketDataActivity()
    dividendTask?.cancel()
    dividendTask = nil
    dividendUpdating = false
    dividendWarnings = []
    dividendProgress = 0
    dividendTotal = 0
    exchangeRateTask?.cancel()
    exchangeRateTask = nil
    exchangeRatesUpdating = false
    calculation?.cancel()
    calculation = nil
    busy = false
  }

  private struct LoadedPortfolio {
    let document: PortfolioDocument
    let info: StoreInfo
    let history: [HistoryEntry]
    let canRedo: Bool

    init(store: PortfolioStore) throws {
      let snapshot = try store.snapshot()
      document = try hydrateLegacyMetadata(snapshot.document)
      info = snapshot.info
      history = try store.history()
      canRedo = try store.canRedo()
    }
  }

  private func apply(_ loaded: LoadedPortfolio) {
    document = loaded.document
    if !reportScopeSelection.exists(in: document) { reportScopeSelection = .client }
    revision = loaded.info.revision
    projectName = loaded.info.name
    history = loaded.history
    redoAvailable = loaded.canRedo
    databaseReady = true
    refresh()
  }

  private func activate(_ candidate: PortfolioStore, replacing entry: RecentPortfolio?) throws {
    let loaded = try LoadedPortfolio(store: candidate)
    databaseReady = false
    cancelDocumentWork()
    stopPlanClock()
    store = candidate
    activeDatabaseURL = candidate.url
    selectedPortfolioId = nil
    selection = .overview
    overview = nil
    marketDataFreshness = nil
    marketDataActivity = MarketDataActivity.load(database: candidate.url, directory: dataDirectory)
    error = nil
    apply(loaded)
    rememberOpened(candidate.url, replacing: entry)
    status = L10n.text("Opened %@", projectName)
    if runBackgroundWork {
      runDuePlans()
      startPlanClock()
    }
  }
  private func startPlanClock() {
    planClock = Task { [weak self] in
      var previousDay = Self.day(Date())
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
        let currentDay = Self.day(Date())
        if currentDay != previousDay {
          previousDay = currentDay
          self?.runDuePlans()
        }
      }
    }
  }

  private func stopPlanClock() {
    planClock?.cancel()
    planClock = nil
  }

  func setPendingImportDraft(_ pending: Bool, source: UUID, for identity: UUID) {
    guard databaseReady, identity == documentIdentity else { return }
    if pending { pendingImportDrafts.insert(source) } else { pendingImportDrafts.remove(source) }
  }

  func confirmLeavingDatabase() -> Bool {
    guard !confirmingDatabaseExit else { return false }
    guard databaseReady,
      !pendingImportDrafts.isEmpty || portfolioWindow?.attachedSheet != nil
    else { return true }
    confirmingDatabaseExit = true
    defer { confirmingDatabaseExit = false }
    let alert = NSAlert()
    alert.messageText = L10n.text("Discard open drafts?")
    alert.informativeText = L10n.text(
      "Saved changes will be kept. Open drafts and import previews will close."
    )
    alert.addButton(withTitle: L10n.text("Cancel")).keyEquivalent = "\u{1b}"
    let discard = alert.addButton(withTitle: L10n.text("Discard Drafts"))
    discard.hasDestructiveAction = true
    return alert.runModal() == .alertSecondButtonReturn
  }

  func closeDatabase() {
    guard confirmLeavingDatabase() else { return }
    endDatabaseSession()
  }

  func endDatabaseSession() {
    databaseReady = false
    cancelDocumentWork()
    stopPlanClock()
    store = nil
    activeDatabaseURL = nil
    document = PortfolioDocument()
    revision = 0
    projectName = ""
    history = []
    redoAvailable = false
    selectedPortfolioId = nil
    selection = .overview
    overview = nil
    error = nil
    status = L10n.text("No portfolio open")
  }

  private func saveRecentPortfolios() {
    do { try catalog?.save(recentPortfolios) } catch {
      self.error = L10n.text(
        "Could not save the recent portfolios: %@", error.localizedDescription)
    }
  }

  private func rememberOpened(_ url: URL, replacing entry: RecentPortfolio?) {
    guard catalog != nil else { return }
    let duplicate = recentPortfolios.first { PortfolioStore.refersToSameFile($0.url, url) }
    var opened = RecentPortfolio(url: url, name: projectName, lastOpenedAt: Date())
    opened.id = entry?.id ?? duplicate?.id ?? opened.id
    recentPortfolios.removeAll {
      $0.id == entry?.id || PortfolioStore.refersToSameFile($0.url, url)
    }
    recentPortfolios.insert(opened, at: 0)
    saveRecentPortfolios()
  }

  func removeRecentPortfolio(_ entry: RecentPortfolio) {
    recentPortfolios.removeAll { $0.id == entry.id }
    saveRecentPortfolios()
  }

  func openDatabase(_ url: URL, replacing entry: RecentPortfolio? = nil) {
    if databaseReady, let activeDatabaseURL,
      PortfolioStore.refersToSameFile(activeDatabaseURL, url)
    {
      error = nil
      rememberOpened(activeDatabaseURL, replacing: entry)
      return
    }
    guard confirmLeavingDatabase() else { return }
    do { try activate(PortfolioStore.openExisting(url), replacing: entry) } catch {
      self.error = error.localizedDescription
    }
  }

  func chooseOpenDatabase() {
    chooseOpenDatabase(replacing: nil)
  }

  func chooseOpenDatabase(replacing entry: RecentPortfolio?) {
    let identity = documentIdentity
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
    panel.message = L10n.text("Open a Vermögen database")
    if let entry { panel.directoryURL = entry.url.deletingLastPathComponent() }
    if panel.runModal() == .OK, let url = panel.url, identity == documentIdentity {
      openDatabase(url, replacing: entry)
    }
  }

  func chooseNewDatabase() {
    let identity = documentIdentity
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
    panel.nameFieldStringValue = L10n.text("My Portfolio.sqlite")
    panel.message = L10n.text("Choose a location for a new Vermögen database")
    let directory = dataDirectory.appendingPathComponent("Portfolios", isDirectory: true)
    do {
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      panel.directoryURL = directory
    } catch {
      panel.message = L10n.text(
        "The default folder is unavailable. Choose another location.")
    }
    if panel.runModal() == .OK, let url = panel.url, identity == documentIdentity {
      createDatabase(url)
    }
  }

  func createDatabase(_ url: URL) {
    guard confirmLeavingDatabase() else { return }
    do {
      let candidate = try PortfolioStore.createNew(url)
      try candidate.save(
        PortfolioDocument(), name: url.deletingPathExtension().lastPathComponent,
        description: "Neues Vermögen", recordHistory: false)
      try activate(candidate, replacing: nil)
    } catch { self.error = error.localizedDescription }
  }

  @discardableResult func reload() -> Bool {
    guard let store else { return false }
    do {
      apply(try LoadedPortfolio(store: store))
      if let index = recentPortfolios.firstIndex(where: { $0.url == store.url.standardizedFileURL }),
        recentPortfolios[index].name != projectName
      {
        recentPortfolios[index].name = projectName
        saveRecentPortfolios()
      }
      return true
    } catch {
      endDatabaseSession()
      self.error = error.localizedDescription
      return false
    }
  }
  func refresh() {
    guard databaseReady else { return }
    calculation?.cancel()
    let snapshot = document
    let request = options
    let scope: ReportScopeSelection = selection == .overview ? .client : reportScopeSelection
    overview = nil
    marketDataFreshness = nil
    busy = true
    calculation = Task {
      let today = Self.day(Date())
      let worker = Task.detached(priority: .userInitiated) {
        Result {
          let context = try scope.prepare(in: snapshot, options: request)
          let overview = try calculateScopedOverview(context)
          let freshness = try calculateMarketDataFreshness(context.document, overview: overview, today: today)
          return (overview, freshness)
        }
      }
      let result = await withTaskCancellationHandler {
        await worker.value
      } onCancel: {
        worker.cancel()
      }
      guard !Task.isCancelled else { return }
      switch result {
      case .success(let value):
        overview = value.0
        marketDataFreshness = value.1
      case .failure(let failure): error = failure.localizedDescription
      }
      busy = false
    }
  }
  @discardableResult func saveDocument(
    _ updated: PortfolioDocument, description: String = "Änderung", statusMessage: String? = nil
  ) -> Bool {
    guard databaseReady, let store else {
      error = L10n.text("The database is unavailable.")
      return false
    }
    let savedRevision: Int64
    do {
      try LedgerCommands.validate(updated)
      try validatePortfolioGroupReferences(updated)
      try validateChartProfileReferences(updated)
      savedRevision = try store.save(
        updated, name: projectName, description: description, expectedRevision: revision)
    } catch {
      self.error = error.localizedDescription
      return false
    }
    document = updated
    revision = savedRevision
    error = nil
    status = statusMessage ?? L10n.legacyText(description)
    do {
      history = try store.history()
      redoAvailable = try store.canRedo()
    } catch {
      // The transaction has committed. A later history read must not report the save as failed.
      history = []
      redoAvailable = false
      self.error = L10n.text(
        "The change was saved, but its history could not be loaded: %@",
        error.localizedDescription)
    }
    if !reportScopeSelection.exists(in: document) { reportScopeSelection = .client }
    refresh()
    return true
  }
  @discardableResult func updateDocument(
    _ description: String = "Änderung", statusMessage: String? = nil,
    _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool {
    var updated = document
    do {
      try edit(&updated)
      return saveDocument(updated, description: description, statusMessage: statusMessage)
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  @discardableResult func saveTransaction(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) -> Bool {
    updateDocument("Buchung gespeichert") {
      try LedgerCommands.upsert(
        transaction, in: &$0, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId,
        targetAmount: targetAmount)
    }
  }
  @discardableResult func deleteTransaction(_ id: String) -> Bool {
    updateDocument("Buchung gelöscht") { LedgerCommands.deleteTransaction(id, in: &$0) }
  }
  @discardableResult func commitDeliveryReversal(
    _ preview: DeliveryReversalPreview, expected: DocumentStamp
  ) -> Bool {
    guard requireCurrentDocument(expected) else { return false }
    do {
      let updated = try applyDeliveryReversal(preview, to: document)
      return saveDocument(updated, description: "Lieferrichtung umgekehrt")
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  @discardableResult func deleteTransactions(
    _ ids: Set<String>, expectedIdentity: UUID, expectedRevision: Int64
  ) -> Bool {
    guard databaseReady, expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text(
        "The portfolio changed while you were making a selection. Please select the transactions again.")
      return false
    }
    return updateDocument("Ausgewählte Buchungen gelöscht") {
      try LedgerCommands.deleteTransactions(ids, in: &$0)
    }
  }
  func undo() {
    guard databaseReady, let store else {
      error = L10n.text("The database is unavailable.")
      return
    }
    do {
      try store.undo(expectedRevision: revision)
      guard reload() else { return }
      status = L10n.text("Last change undone")
    } catch { self.error = error.localizedDescription }
  }
  func redo() {
    guard databaseReady, let store else {
      error = L10n.text("The database is unavailable.")
      return
    }
    do {
      try store.redo(expectedRevision: revision)
      guard reload() else { return }
      status = L10n.text("Change redone")
    } catch { self.error = error.localizedDescription }
  }
  func requireCurrentDocument(_ stamp: DocumentStamp) -> Bool {
    guard databaseReady, stamp == DocumentStamp(self) else {
      error = L10n.text(
        "The portfolio changed while you were choosing a file or confirming the action. Please start again."
      )
      return false
    }
    return true
  }
  @discardableResult func commitReplacement(
    _ replacement: PortfolioDocument, name: String, description: String,
    expected: DocumentStamp
  ) -> Bool {
    guard requireCurrentDocument(expected), let store else { return false }
    do {
      try LedgerCommands.validate(replacement)
      try validatePortfolioGroupReferences(replacement)
      try validateChartProfileReferences(replacement)
      try store.save(replacement, name: name, description: description, expectedRevision: expected.revision)
      cancelDocumentWork()
      marketDataActivity = MarketDataActivity()
      saveMarketDataActivity()
      guard reload() else { return false }
      error = nil
      status = L10n.legacyText(description)
      return true
    } catch { self.error = error.localizedDescription; return false }
  }
  func importXML(_ url: URL) {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    let stamp = DocumentStamp(self)
    do {
      guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 64 * 1024 * 1024
      else { throw LedgerError.invalid(L10n.text("The import file exceeds 64 MB.")) }
      let xml = try String(contentsOf: url, encoding: .utf8)
      var imported = try parsePortfolioXML(xml)
      imported.exchangeRates = document.exchangeRates
      try LedgerCommands.validate(imported)
      if document.rawXml != nil || !document.transactions.isEmpty
        || !document.accounts.isEmpty || !document.securities.isEmpty
        || !document.portfolios.isEmpty
      {
        let alert = NSAlert()
        alert.messageText = L10n.text("Replace the open portfolio?")
        alert.informativeText = L10n.text(
          "The file “%@” contains %@ securities and %@ transactions. It will replace the data in “%@”. You can restore the current state with Undo.",
          url.lastPathComponent, String(imported.securities.count),
          String(imported.transactions.count), projectName)
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.text("Cancel"))
        alert.addButton(withTitle: L10n.text("Replace Portfolio"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
      }
      guard commitReplacement(imported, name: url.deletingPathExtension().lastPathComponent,
        description: "PP-XML importiert", expected: stamp) else { return }
      status = L10n.text("Transactions imported: %@", String(imported.transactions.count))
      if imported.exchangeRates?.isEmpty != false
        && (imported.securities.contains { $0.currency != imported.baseCurrency }
          || imported.accounts.contains { $0.currency != imported.baseCurrency })
      {
        updateExchangeRates()
      }
    } catch { self.error = error.localizedDescription }
  }
  func exportXML(_ url: URL) {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    do {
      try exportPortfolioXML(document).write(to: url, atomically: true, encoding: .utf8)
      status = L10n.text("PP XML exported")
    } catch { self.error = error.localizedDescription }
  }
  func chooseImport() {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    let stamp = DocumentStamp(self)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.xml]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.message = L10n.text("Choose a Portfolio Performance XML file")
    if panel.runModal() == .OK, let url = panel.url, requireCurrentDocument(stamp) { importXML(url) }
  }
  func chooseExport() {
    let stamp = DocumentStamp(self)
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.xml]
    panel.nameFieldStringValue = "Vermoegen.xml"
    if panel.runModal() == .OK, let url = panel.url, requireCurrentDocument(stamp) { exportXML(url) }
  }
  func chooseBackup() {
    guard databaseReady, let store else {
      error = L10n.text("The database is unavailable.")
      return
    }
    let stamp = DocumentStamp(self)
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Vermoegen-\(Self.day(Date())).sqlite"
    if panel.runModal() == .OK, let url = panel.url, requireCurrentDocument(stamp) {
      do {
        try store.backup(to: url)
        error = nil
        status = L10n.text("Database backup created")
      } catch { self.error = error.localizedDescription }
    }
  }
  func chooseRestore() {
    chooseRestore(expected: DocumentStamp(self))
  }
  func chooseRestore(expected stamp: DocumentStamp) {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    guard requireCurrentDocument(stamp) else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
    panel.message = L10n.text(
      "Choose a Vermögen database backup. You can restore the current state with Undo."
    )
    if panel.runModal() == .OK, let url = panel.url {
      do {
        let restored = try PortfolioStore.readBackup(url)
        guard commitReplacement(restored.document, name: restored.name,
          description: "Datenbanksicherung wiederhergestellt", expected: stamp) else { return }
        status = L10n.text("Backup restored")
      } catch { self.error = error.localizedDescription }
    }
  }
  func updateExchangeRates() {
    guard databaseReady, !exchangeRatesUpdating else { return }
    let identity = documentIdentity
    exchangeRatesUpdating = true
    exchangeRateTask = Task {
      defer { if identity == documentIdentity { exchangeRatesUpdating = false } }
      do {
        let rates = try await downloadECBRates()
        guard !Task.isCancelled, identity == documentIdentity else { return }
        let changed = document.exchangeRates != rates
        let saved = updateDocument("EZB-Wechselkurse aktualisiert") { document in
          document.exchangeRates = rates
        }
        marketDataActivity.exchangeRates.finish(at: Date(), succeeded: saved, changed: saved && changed)
        saveMarketDataActivity()
      } catch {
        guard !Task.isCancelled, identity == documentIdentity else { return }
        marketDataActivity.exchangeRates.finish(at: Date(), succeeded: false, changed: false)
        saveMarketDataActivity()
        self.error = error.localizedDescription
      }
    }
  }
  func updateQuotes(securityId: String, mode: QuoteUpdateMode = .both) {
    startQuoteUpdate(document.securities.filter { $0.id == securityId }, mode: mode)
  }
  func updateQuotes(securityIds: Set<String>, mode: QuoteUpdateMode = .both) {
    // Explicit selection can include retired securities, like PP's table action.
    startQuoteUpdate(
      document.securities.filter {
        securityIds.contains($0.id)
          && ((mode != .latest && ($0.feed ?? "MANUAL") != "MANUAL")
            || (mode != .historical && canRequestLatestQuote(for: $0)))
      }, mode: mode)
  }
  func updateAllQuotes() { updateAllQuotes(mode: .both) }
  func updateAllQuotes(mode: QuoteUpdateMode) {
    startQuoteUpdate(
      document.securities.filter {
        $0.retired != true
          && ((mode != .latest && ($0.feed ?? "MANUAL") != "MANUAL")
            || (mode != .historical && canRequestLatestQuote(for: $0)))
      }, mode: mode)
  }
  func cancelQuoteUpdate() { quoteTask?.cancel() }
  private func startQuoteUpdate(_ securities: [Security], mode: QuoteUpdateMode) {
    guard databaseReady, !quoteUpdating else { return }
    guard !securities.isEmpty else {
      error = L10n.text("None of the selected securities has a matching quote source.")
      return
    }
    quoteUpdating = true
    quoteProgress = 0
    quoteTotal = securities.count
    quoteWarnings = []
    let identity = documentIdentity
    quoteTask = Task {
      defer { if identity == documentIdentity { quoteUpdating = false } }
      var histories: [(Security, QuoteResult)] = []
      var latestQuotes: [(Security, LatestQuote)] = []
      var messages: [String] = []
      @MainActor func access(for security: Security) async throws -> (String?, String?) {
        let token =
          security.feed == "PP" && ppQuoteRequiresAuthentication(security.ticker ?? "")
          ? try await ppAuthentication.apiAccessToken() : nil
        let key = try QuoteAPIProvider(rawValue: security.feed ?? "").flatMap {
          try QuoteAPIKeyStore.read($0)
        }
        return (token, key)
      }
      for security in securities {
        if mode != .latest && (security.feed ?? "MANUAL") != "MANUAL" {
          do {
            try Task.checkCancellation()
            let (token, key) = try await access(for: security)
            let result = try await downloadQuotes(
              for: security,
              from: security.prices.map(\.date).max() ?? "2000-01-01",
              ppAccessToken: token, apiKey: key)
            histories.append((security, result))
            messages += result.warnings.map { "\(security.name): \($0)" }
          } catch is CancellationError {
            if identity == documentIdentity { status = L10n.text("Quote retrieval canceled") }
            return
          } catch {
            messages.append(
              L10n.text("%@, historical quotes: %@", security.name, error.localizedDescription))
          }
        }
        guard !Task.isCancelled, identity == documentIdentity else { return }
        if mode != .historical && canRequestLatestQuote(for: security) {
          do {
            let configured = configuredLatestSecurity(for: security)
            let (token, key) = try await access(for: configured)
            if let result = try await downloadLatestQuote(
              for: security,
              ppAccessToken: token, apiKey: key)
            {
              latestQuotes.append((security, result))
              messages += result.warnings.map {
                L10n.text("%@, latest quote: %@", security.name, $0)
              }
            }
          } catch is CancellationError {
            if identity == documentIdentity { status = L10n.text("Quote retrieval canceled") }
            return
          } catch {
            messages.append(
              L10n.text("%@, latest quote: %@", security.name, error.localizedDescription))
          }
        }
        guard identity == documentIdentity else { return }
        quoteProgress += 1
      }
      guard identity == documentIdentity else { return }
      guard !Task.isCancelled else {
        status = L10n.text("Quote retrieval canceled")
        return
      }
      var updated = document
      var accepted: Set<String> = []
      var historyCount = 0
      var latestCount = 0
      // Merge latest first: an index-history basis migration can change its own
      // source identity. Neither path overwrites the other price collection.
      for (security, result) in latestQuotes {
        do {
          guard let index = updated.securities.firstIndex(where: { $0.id == security.id }) else {
            throw MarketDataError.invalid(L10n.text("The security has been removed."))
          }
          if try mergeDownloadedLatestQuote(
            result, snapshot: security, into: &updated.securities[index])
          {
            accepted.insert(security.id)
            latestCount += 1
          }
        } catch { messages.append("\(security.name): \(error.localizedDescription)") }
      }
      for (security, result) in histories where !result.prices.isEmpty {
        do {
          guard let index = updated.securities.firstIndex(where: { $0.id == security.id }) else {
            throw MarketDataError.invalid(L10n.text("The security has been removed."))
          }
          let previous = updated.securities[index]
          try mergeDownloadedQuotes(result, snapshot: security, into: &updated.securities[index])
          if previous != updated.securities[index] {
            accepted.insert(security.id)
            historyCount += result.prices.count
          }
        } catch { messages.append("\(security.name): \(error.localizedDescription)") }
      }
      quoteWarnings = messages
      var saved = true
      if !accepted.isEmpty {
        saved = saveDocument(
          updated,
          description:
            "\(historyCount) historische und \(latestCount) aktuelle Kurse für \(accepted.count) Wertpapiere übernommen",
          statusMessage: L10n.text(
            "Quotes saved for %3$@ securities: %1$@ historical, %2$@ latest",
            String(historyCount), String(latestCount), String(accepted.count))
        )
      } else {
        status = L10n.text("No new quotes saved")
        if !messages.isEmpty { error = messages.prefix(12).joined(separator: "\n") }
      }
      marketDataActivity.quotes.finish(
        at: Date(), succeeded: saved && messages.isEmpty,
        changed: saved && !accepted.isEmpty)
      saveMarketDataActivity()
    }
  }
  private func saveMarketDataActivity() {
    guard let activeDatabaseURL else { return }
    // The current session retains accurate times even if local metadata cannot be saved.
    try? marketDataActivity.save(database: activeDatabaseURL, directory: dataDirectory)
  }
  func cancelDividendUpdate() { dividendTask?.cancel() }
  func updateDividends(securityIds: Set<String>? = nil) {
    guard databaseReady, !dividendUpdating else { return }
    let securities = document.securities.filter { security in
      (securityIds.map { $0.contains(security.id) } ?? (security.retired != true))
        && canRequestDividendEvents(for: security)
    }
    guard !securities.isEmpty else {
      error = L10n.text("None of the selected securities has a valid ISIN.")
      return
    }
    let key: String
    do {
      guard let savedKey = try QuoteAPIKeyStore.read(.divvyDiary), !savedKey.isEmpty else {
        error = L10n.text("Enter a DivvyDiary API key in Settings.")
        return
      }
      key = savedKey
    } catch {
      self.error = error.localizedDescription
      return
    }
    dividendUpdating = true
    dividendProgress = 0
    dividendTotal = securities.count
    dividendWarnings = []
    let identity = documentIdentity
    dividendTask = Task {
      defer { if identity == documentIdentity { dividendUpdating = false } }
      var downloads: [(Security, [SecurityEvent])] = []
      var messages: [String] = []
      for security in securities {
        do {
          try Task.checkCancellation()
          let events = try await downloadDivvyDiaryDividends(for: security, apiKey: key)
          downloads.append((security, events))
        } catch is CancellationError {
          if identity == documentIdentity { status = L10n.text("Dividend retrieval canceled") }
          return
        } catch { messages.append("\(security.name): \(error.localizedDescription)") }
        guard identity == documentIdentity else { return }
        dividendProgress += 1
      }
      guard identity == documentIdentity else { return }
      guard !Task.isCancelled else {
        status = L10n.text("Dividend retrieval canceled")
        return
      }
      var updated = document
      var accepted = 0
      var added = 0
      var removed = 0
      for (snapshot, events) in downloads {
        do {
          guard let index = updated.securities.firstIndex(where: { $0.id == snapshot.id }) else {
            throw MarketDataError.invalid(L10n.text("The security has been removed."))
          }
          let result = try mergeDownloadedDividendEvents(
            events, snapshot: snapshot, into: &updated.securities[index])
          if result.changed {
            accepted += 1
            added += result.added
            removed += result.removed
          }
        } catch { messages.append("\(snapshot.name): \(error.localizedDescription)") }
      }
      dividendWarnings = messages
      guard accepted > 0 else {
        status = L10n.text("No dividend events changed")
        if !messages.isEmpty { error = messages.prefix(12).joined(separator: "\n") }
        return
      }
      // Export validation protects existing XML references and unknown event metadata before saving.
      let candidate = updated
      let expectedRevision = revision
      let worker = Task.detached(priority: .userInitiated) {
        try validatePortfolioXMLMutation(candidate)
      }
      do {
        try await withTaskCancellationHandler {
          try await worker.value
        } onCancel: {
          worker.cancel()
        }
        guard identity == documentIdentity else { return }
        guard !Task.isCancelled else {
          status = L10n.text("Dividend retrieval canceled")
          return
        }
        guard expectedRevision == revision else {
          error = L10n.text(
            "The portfolio changed during validation. Please retrieve the dividend events again."
          )
          return
        }
        saveDocument(
          candidate,
          description:
            "Dividendenereignisse für \(accepted) Wertpapiere aktualisiert (\(added) ergänzt, \(removed) entfernt)",
          statusMessage: L10n.text(
            "Dividend events updated for %@ securities (%@ added, %@ removed)",
            String(accepted), String(added), String(removed))
        )
      } catch {
        guard identity == documentIdentity else { return }
        if Task.isCancelled {
          status = L10n.text("Dividend retrieval canceled")
        } else {
          self.error = error.localizedDescription
        }
      }
    }
  }
  func signInToPP() {
    guard !ppSigningIn else { return }
    ppSigningIn = true
    ppLoginTask = Task {
      defer {
        ppSigningIn = false
        ppSignedIn = ppAuthentication.hasSession
      }
      do {
        try await ppAuthentication.signIn { NSWorkspace.shared.open($0) }
        status = L10n.text("Signed in with Portfolio Performance ID")
      } catch is CancellationError { status = L10n.text("Sign-in canceled") } catch {
        self.error = error.localizedDescription
      }
    }
  }
  @discardableResult func saveQuoteAPIKey(_ key: String, provider: QuoteAPIProvider) -> Bool {
    do {
      try QuoteAPIKeyStore.save(key, for: provider)
      configuredQuoteProviders = Set(
        QuoteAPIProvider.allCases.filter(QuoteAPIKeyStore.contains).map(\.rawValue))
      status =
        key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? L10n.text("API key for %@ removed", provider.title)
        : L10n.text("API key for %@ saved", provider.title)
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  func cancelPPSignIn() {
    ppLoginTask?.cancel()
    ppAuthentication.cancelSignIn()
  }
  func signOutOfPP() {
    Task {
      do {
        try await ppAuthentication.signOut()
        status = L10n.text("Signed out of the PP quote service")
      } catch { self.error = error.localizedDescription }
      ppSignedIn = ppAuthentication.hasSession
    }
  }
  func runDuePlans() {
    guard databaseReady else { return }
    var updated = document
    var added = 0
    var failures: [String] = []
    for plan in document.plans where plan.autoGenerate {
      do {
        let generated = try generatePlanTransactions(
          updated, planId: plan.id, until: Self.day(Date()), allocateId: { UUID().uuidString })
        if !generated.transactions.isEmpty,
          let index = updated.plans.firstIndex(where: { $0.id == plan.id })
        {
          updated.transactions += generated.transactions
          updated.plans[index].transactionIds = generated.planTransactionIds
          added += generated.dates.count
        }
      } catch { failures.append("\(plan.name): \(error.localizedDescription)") }
    }
    if added > 0 {
      saveDocument(
        updated, description: "\(added) fällige Sparplanausführungen erzeugt",
        statusMessage: L10n.text("Scheduled investment plan transactions created: %@", String(added)))
    }
    if !failures.isEmpty { error = failures.joined(separator: "\n") }
  }
  func duplicateImportIds(_ preview: ImportPreview) -> Set<String> {
    func identity(_ t: PortfolioCore.Transaction) -> String {
      let amount =
        Decimal(string: t.amount).map { NSDecimalNumber(decimal: $0).stringValue } ?? t.amount
      let shares =
        Decimal(string: t.shares).map { NSDecimalNumber(decimal: $0).stringValue } ?? t.shares
      let date =
        t.date.count == 10 ? t.date + "T00:00:00" : t.date.count == 16 ? t.date + ":00" : t.date
      return [t.ownerType, t.ownerId, t.type, date, amount, t.currency, shares, t.securityId ?? ""]
        .joined(separator: "\u{001f}")
    }
    var seen = Set(document.transactions.map(identity))
    var duplicates: Set<String> = []
    for transaction in preview.transactions {
      if !seen.insert(identity(transaction)).inserted { duplicates.insert(transaction.id) }
    }
    let groups = Set(
      preview.transactions.filter { duplicates.contains($0.id) }.compactMap(\.crossEntryId))
    for transaction in preview.transactions
    where transaction.crossEntryId.map(groups.contains) == true {
      duplicates.insert(transaction.id)
    }
    return duplicates
  }
  @discardableResult func commitSecurityCSV(
    _ preview: SecurityCSVPreview, expectedRevision: Int64, expectedIdentity: UUID
  ) -> Bool {
    guard databaseReady, expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text("The portfolio changed since the preview was created. Please load the file again.")
      return false
    }
    guard preview.errors.isEmpty else {
      error = L10n.text("The securities import contains errors. Please correct them before continuing.")
      return false
    }
    guard !preview.created.isEmpty || !preview.updates.isEmpty else {
      error = L10n.text("There are no changes to apply.")
      return false
    }
    var updated = document
    var seen = Set(document.securities.map(\.id))
    var changed = Set<String>()
    for item in preview.updates {
      guard item.before.id == item.after.id, changed.insert(item.before.id).inserted,
        let index = updated.securities.firstIndex(where: { $0.id == item.before.id }),
        updated.securities[index] == item.before else {
        error = L10n.text(
          "A security changed since the preview was created or appears more than once.")
        return false
      }
      // Master-data CSV only changes notes, prices and supported typed attributes
      // of existing securities; identity, feeds and opaque XML metadata stay intact.
      var permitted = item.before
      permitted.note = item.after.note
      permitted.prices = item.after.prices
      permitted.typedAttributes = item.after.typedAttributes
      guard permitted == item.after else {
        error = L10n.text("The preview contains an unsupported change to security details.")
        return false
      }
      updated.securities[index] = item.after
    }
    for security in preview.created {
      guard !security.id.isEmpty, seen.insert(security.id).inserted else {
        error = L10n.text(
          "The preview contains an existing or duplicate security ID.")
        return false
      }
      updated.securities.append(security)
    }
    do {
      // Preserve round-trip safety before writing SQLite, including unknown XML
      // aliases/comments and attribute source paths.
      try validatePortfolioXMLMutation(updated)
    } catch {
      self.error = error.localizedDescription
      return false
    }
    return saveDocument(updated,
      description:
        "Wertpapier-CSV: \(preview.created.count) neu, \(preview.updates.count) geändert",
      statusMessage: L10n.text(
        "Securities CSV: %@ added, %@ updated", String(preview.created.count),
        String(preview.updates.count)))
  }

  @discardableResult func commitPositionCSV(
    _ preview: PositionCSVPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    guard databaseReady, expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text("The portfolio changed since the preview was created. Please load the file again.")
      return false
    }
    do {
      let updated = try applyPositionCSV(
        preview, to: document, includingDuplicates: includingDuplicates)
      let purchases = (updated.transactions.count - document.transactions.count) / 2
      let description = purchases == 1 ? "Ein Kauf importiert" : "\(purchases) Käufe importiert"
      return saveDocument(
        updated, description: "Bestandsliste: \(description)",
        statusMessage: L10n.text(
          "Holdings: %@",
          purchases == 1
            ? L10n.text("One purchase imported")
            : L10n.text("Purchases imported: %@", String(purchases))))
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  @discardableResult func commitImport(
    _ preview: ImportPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    guard preview.errors.isEmpty else {
      error = L10n.text("The import contains errors. Please correct them before continuing.")
      return false
    }
    guard expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text("The portfolio changed since the preview was created. Please load the file again.")
      return false
    }
    let duplicates = duplicateImportIds(preview)
    let includedGroups = Set(
      preview.transactions.filter { includingDuplicates.contains($0.id) }.compactMap(\.crossEntryId)
    )
    let transactions = preview.transactions.filter {
      !duplicates.contains($0.id) || includingDuplicates.contains($0.id)
        || $0.crossEntryId.map(includedGroups.contains) == true
    }
    guard !transactions.isEmpty else {
      error = L10n.text("No new transactions selected for import.")
      return false
    }
    let securities = Set(transactions.compactMap(\.securityId))
    return updateDocument(
      "\(preview.source): \(transactions.count) Buchungen importiert",
      statusMessage: L10n.text(
        "%@: Transactions imported: %@", preview.source, String(transactions.count))
    ) {
      document in
      document.securities += preview.securities.filter { securities.contains($0.id) }
      document.transactions += transactions
    }
  }
}
