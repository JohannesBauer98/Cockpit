import AppContracts
import AppInterface
import AppKit
import Combine
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import UniformTypeIdentifiers

@MainActor final class DocumentSession: ObservableObject, DocumentEditing {
  weak var model: FeatureModel?
  var didActivate: (() -> Void)?
  var confirmXMLReplacement: ((PortfolioDocument, URL) -> Bool)?
  @Published var document = PortfolioDocument()
  @Published var projectName = ""
  @Published var documentIdentity = UUID()
  @Published var activeDatabaseURL: URL?
  @Published var databaseReady = false
  @Published var recentPortfolios: [RecentPortfolio] = []
  @Published var history: [HistoryEntry] = []
  @Published var redoAvailable = false
  var store: PortfolioStore?
  var revision: Int64 = 0
  var pendingImportDrafts: Set<UUID> = []
  var documentRevision: Int64 { revision }
  let dataDirectory: URL
  let catalog: PortfolioCatalog?
  let runBackgroundWork: Bool

  init(store: PortfolioStore) {
    dataDirectory = store.url.deletingLastPathComponent()
    activeDatabaseURL = store.url
    catalog = nil
    runBackgroundWork = false
    self.store = store
  }
  init(dataDirectory: URL, catalogDefaults: UserDefaults?, runBackgroundWork: Bool) {
    self.dataDirectory = dataDirectory
    let catalog = PortfolioCatalog(directory: dataDirectory, defaults: catalogDefaults)
    self.catalog = catalog
    self.runBackgroundWork = runBackgroundWork
    recentPortfolios = catalog.load()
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

  var error: String? {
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
  var status: String {
    get { model?.status ?? "" }
    set { model?.status = newValue }
  }
  func startPlanClock() { model?.startPlanClock() }
  func stopPlanClock() { model?.stopPlanClock() }
  func confirmLeavingDatabase() -> Bool { model?.confirmLeavingDatabase() ?? false }
  func refresh() { model?.refresh() }
  func updateExchangeRates() { model?.updateExchangeRates() }
  func saveMarketDataActivity() { model?.saveMarketDataActivity() }
  func runDuePlans() { model?.runDuePlans() }
  func prepareBackup() -> DatabaseBackupRequest? {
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
    didActivate?()
  }
  func setPendingImportDraft(_ pending: Bool, source: UUID, for identity: UUID) {
    guard databaseReady, identity == documentIdentity else { return }
    if pending { pendingImportDrafts.insert(source) } else { pendingImportDrafts.remove(source) }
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
        guard confirmXMLReplacement?(imported, url) == true else { return }
      }
      guard
        commitReplacement(
          imported, name: url.deletingPathExtension().lastPathComponent,
          description: "PP-XML importiert", expected: stamp)
      else { return }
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
}
