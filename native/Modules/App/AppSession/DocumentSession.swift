import AppContracts
import Combine
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor package protocol DocumentSessionDelegate: AnyObject {
  var error: String? { get set }
  var status: String { get set }
  var marketDataActivity: MarketDataActivity { get set }
  var marketDataFreshness: MarketDataFreshness? { get set }
  var overview: Overview? { get set }
  var reportScopeSelection: ReportScopeSelection { get set }
  var selectedPortfolioId: String? { get set }
  var selection: AppSection { get set }
  var cancelDocumentOperations: (() -> Void)? { get }
  func startPlanClock()
  func stopPlanClock()
  func confirmLeavingDatabase() -> Bool
  func refresh()
  func updateExchangeRates()
  func saveMarketDataActivity()
  func runDuePlans()
}

@MainActor package final class DocumentSession: ObservableObject, DocumentEditing {
  package weak var model: (any DocumentSessionDelegate)?
  package var didActivate: (() -> Void)?
  package var confirmXMLReplacement: ((PortfolioDocument, URL) -> Bool)?
  @Published package var document = PortfolioDocument()
  @Published package var projectName = ""
  @Published package var documentIdentity = UUID()
  @Published package var activeDatabaseURL: URL?
  @Published package var databaseReady = false
  @Published package var recentPortfolios: [RecentPortfolio] = []
  @Published package var history: [HistoryEntry] = []
  @Published package var redoAvailable = false
  private var store: PortfolioStore?
  private var revision: Int64 = 0
  package var pendingImportDrafts: Set<UUID> = []
  package var documentRevision: Int64 { revision }
  package let dataDirectory: URL
  private let catalog: PortfolioCatalog?
  private let runBackgroundWork: Bool

  package init(store: PortfolioStore) {
    dataDirectory = store.url.deletingLastPathComponent()
    activeDatabaseURL = store.url
    catalog = nil
    runBackgroundWork = false
    self.store = store
  }
  package init(dataDirectory: URL, catalogDefaults: UserDefaults?, runBackgroundWork: Bool) {
    self.dataDirectory = dataDirectory
    let catalog = PortfolioCatalog(directory: dataDirectory, defaults: catalogDefaults)
    self.catalog = catalog
    self.runBackgroundWork = runBackgroundWork
    recentPortfolios = catalog.load()
  }
  fileprivate struct LoadedPortfolio {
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

  package var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  private var marketDataActivity: MarketDataActivity {
    get { model?.marketDataActivity ?? MarketDataActivity() }
    set { model?.marketDataActivity = newValue }
  }
  private var marketDataFreshness: MarketDataFreshness? {
    get { model?.marketDataFreshness }
    set { model?.marketDataFreshness = newValue }
  }
  private var overview: Overview? {
    get { model?.overview }
    set { model?.overview = newValue }
  }
  private var reportScopeSelection: ReportScopeSelection {
    get { model?.reportScopeSelection ?? .client }
    set { model?.reportScopeSelection = newValue }
  }
  private var selectedPortfolioId: String? {
    get { model?.selectedPortfolioId }
    set { model?.selectedPortfolioId = newValue }
  }
  private var selection: AppSection {
    get { model?.selection ?? .overview }
    set { model?.selection = newValue }
  }
  package var status: String {
    get { model?.status ?? "" }
    set { model?.status = newValue }
  }
  package func startPlanClock() { model?.startPlanClock() }
  package func stopPlanClock() { model?.stopPlanClock() }
  package func confirmLeavingDatabase() -> Bool { model?.confirmLeavingDatabase() ?? false }
  package func refresh() { model?.refresh() }
  package func updateExchangeRates() { model?.updateExchangeRates() }
  package func saveMarketDataActivity() { model?.saveMarketDataActivity() }
  package func runDuePlans() { model?.runDuePlans() }
  package func prepareBackup() -> DatabaseBackupRequest? {
    guard databaseReady, let store else { return nil }
    return DatabaseBackupRequest { try store.backup(to: $0) }
  }
  private func cancelDocumentWork() {
    documentIdentity = UUID()
    pendingImportDrafts.removeAll()
    model?.cancelDocumentOperations?()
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
  // The background reader transfers ownership of a fresh connection. The
  // live session and its connection are only accessed on the main actor.
  package struct PreparedDatabaseOpen {
    fileprivate let store: PortfolioStore
    fileprivate let loaded: LoadedPortfolio
  }

  package nonisolated static func prepareDatabaseOpen(
    _ url: URL, prepareFile: @escaping @Sendable () throws -> Void = {}
  ) async throws -> sending PreparedDatabaseOpen {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          try prepareFile()
          let store = try PortfolioStore.openExisting(url)
          let loaded = try LoadedPortfolio(store: store)
          continuation.resume(returning: PreparedDatabaseOpen(store: store, loaded: loaded))
        } catch { continuation.resume(throwing: error) }
      }
    }
  }

  package func activatePreparedDatabase(_ prepared: consuming PreparedDatabaseOpen, replacing entry: RecentPortfolio?) {
    activate(prepared.store, loaded: prepared.loaded, replacing: entry)
  }

  private func activate(_ candidate: PortfolioStore, replacing entry: RecentPortfolio?) throws {
    activate(candidate, loaded: try LoadedPortfolio(store: candidate), replacing: entry)
  }

  private func activate(_ candidate: PortfolioStore, loaded: LoadedPortfolio, replacing entry: RecentPortfolio?) {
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
    didActivate?()
  }
  package func setPendingImportDraft(_ pending: Bool, source: UUID, for identity: UUID) {
    guard databaseReady, identity == documentIdentity else { return }
    if pending { pendingImportDrafts.insert(source) } else { pendingImportDrafts.remove(source) }
  }
  package func closeDatabase() {
    guard confirmLeavingDatabase() else { return }
    endDatabaseSession()
  }
  package func endDatabaseSession() {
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
  package func removeRecentPortfolio(_ entry: RecentPortfolio) {
    recentPortfolios.removeAll { $0.id == entry.id }
    saveRecentPortfolios()
  }
  package func openDatabase(_ url: URL, replacing entry: RecentPortfolio? = nil) {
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
  package func createDatabase(_ url: URL) {
    guard confirmLeavingDatabase() else { return }
    do {
      let candidate = try PortfolioStore.createNew(url)
      try candidate.save(
        PortfolioDocument(), name: url.deletingPathExtension().lastPathComponent,
        description: "Neues Vermögen", recordHistory: false)
      try activate(candidate, replacing: nil)
    } catch { self.error = error.localizedDescription }
  }
  @discardableResult package func reload() -> Bool {
    guard let store else { return false }
    do {
      apply(try LoadedPortfolio(store: store))
      if let index = recentPortfolios.firstIndex(where: { $0.url == store.url.standardizedFileURL }
      ),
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
  @discardableResult package func saveDocument(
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
  @discardableResult package func updateDocument(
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
  @discardableResult package func commitDeliveryReversal(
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
  package func undo() {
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
  package func redo() {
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
  package func requireCurrentDocument(_ stamp: DocumentStamp) -> Bool {
    guard databaseReady, stamp == DocumentStamp(self) else {
      error = L10n.text(
        "The portfolio changed while you were choosing a file or confirming the action. Please start again."
      )
      return false
    }
    return true
  }
  @discardableResult package func commitReplacement(
    _ replacement: PortfolioDocument, name: String, description: String,
    expected: DocumentStamp
  ) -> Bool {
    guard requireCurrentDocument(expected), let store else { return false }
    do {
      try LedgerCommands.validate(replacement)
      try validatePortfolioGroupReferences(replacement)
      try validateChartProfileReferences(replacement)
      try store.save(
        replacement, name: name, description: description, expectedRevision: expected.revision)
      cancelDocumentWork()
      marketDataActivity = MarketDataActivity()
      saveMarketDataActivity()
      guard reload() else { return false }
      error = nil
      status = L10n.legacyText(description)
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  package struct XMLImportRequest: Identifiable, Sendable {
    package var id: UUID { requestID }
    package let document: PortfolioDocument
    package let url: URL
    package let expected: DocumentStamp
    package let replacesData: Bool
    fileprivate let requestID = UUID()
  }

  package func prepareXMLImport(_ url: URL) throws -> XMLImportRequest {
    guard databaseReady else { throw LedgerError.invalid(L10n.text("The database is unavailable.")) }
    return try Self.readXMLImport(url, current: document, stamp: DocumentStamp(self))
  }

  package func prepareXMLImportInBackground(_ url: URL) async throws -> XMLImportRequest {
    guard databaseReady else { throw LedgerError.invalid(L10n.text("The database is unavailable.")) }
    let current = document
    let stamp = DocumentStamp(self)
    return try await Task.detached(priority: .userInitiated) {
      let access = url.startAccessingSecurityScopedResource()
      defer { if access { url.stopAccessingSecurityScopedResource() } }
      return try Self.readXMLImport(url, current: current, stamp: stamp)
    }.value
  }

  private nonisolated static func readXMLImport(
    _ url: URL, current: PortfolioDocument, stamp: DocumentStamp
  ) throws -> XMLImportRequest {
    guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 64 * 1024 * 1024
    else { throw LedgerError.invalid(L10n.text("The import file exceeds 64 MB.")) }
    let xml = try String(contentsOf: url, encoding: .utf8)
    var imported = try parsePortfolioXML(xml)
    imported.exchangeRates = current.exchangeRates
    try LedgerCommands.validate(imported)
    return XMLImportRequest(
      document: imported, url: url, expected: stamp,
      replacesData: current.rawXml != nil || !current.transactions.isEmpty
        || !current.accounts.isEmpty || !current.securities.isEmpty || !current.portfolios.isEmpty)
  }

  @discardableResult package func applyXMLImport(_ request: XMLImportRequest) -> Bool {
    let imported = request.document
    guard commitReplacement(
      imported, name: request.url.deletingPathExtension().lastPathComponent,
      description: "PP-XML importiert", expected: request.expected
    ) else { return false }
    status = L10n.text("Transactions imported: %@", String(imported.transactions.count))
    if imported.exchangeRates?.isEmpty != false
      && (imported.securities.contains { $0.currency != imported.baseCurrency }
        || imported.accounts.contains { $0.currency != imported.baseCurrency })
    {
      updateExchangeRates()
    }
    return true
  }

  package func importXML(_ url: URL) {
    do {
      let request = try prepareXMLImport(url)
      if request.replacesData, confirmXMLReplacement?(request.document, url) != true { return }
      applyXMLImport(request)
    } catch { self.error = error.localizedDescription }
  }

  package func exportXML(_ url: URL) {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    do {
      try exportPortfolioXML(document).write(to: url, atomically: true, encoding: .utf8)
      status = L10n.text("PP XML exported")
    } catch { self.error = error.localizedDescription }
  }
}
