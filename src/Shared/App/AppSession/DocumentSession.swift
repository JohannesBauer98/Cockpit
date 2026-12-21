import AppContracts
import Combine
import Foundation
import os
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
  private var linkedFile: LinkedPortfolioFile?
  private var linkedWrite: Task<Void, Never>?
  private let writer = PortfolioWriter()
  @Published package private(set) var isSavingPortfolio = false
  @Published private var isPublishingLinkedFile = false
  @Published package private(set) var isOpeningDatabase = false
  @Published package private(set) var linkedFileStatus: String?
  package var portfolioWritePhase: PortfolioWritePhase? {
    if isSavingPortfolio { return .saving }
    if isPublishingLinkedFile { return .publishing }
    return nil
  }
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
    LinkedPortfolioFile.removeAbandonedWorkspaces(in: dataDirectory)
    let saved = catalog.load()
    let recoveries = LinkedPortfolioFile.recoveries(in: dataDirectory)
    recentPortfolios = recoveries + saved.filter { entry in !recoveries.contains { $0.url == entry.url } }
  }
  fileprivate struct LoadedPortfolio: Sendable {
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
  package func requireLinkedWriteFinished() -> Bool {
    guard requireLocalSaveFinished() else { return false }
    guard linkedWrite == nil else {
      error = L10n.text("Wait for the linked file to finish saving before closing or switching portfolios.")
      return false
    }
    return true
  }

  package func confirmLeavingDatabase() -> Bool {
    requireLinkedWriteFinished() && (model?.confirmLeavingDatabase() ?? false)
  }
  package func refresh() { model?.refresh() }
  package func updateExchangeRates() { model?.updateExchangeRates() }
  package func saveMarketDataActivity() { model?.saveMarketDataActivity() }
  package func runDuePlans() { model?.runDuePlans() }
  package func prepareBackup() -> DatabaseBackupRequest? {
    guard databaseReady, let store, let location = store.location, requireLocalSaveFinished() else { return nil }
    let expected = DocumentStamp(self)
    let linkedSource = linkedFile?.source
    let checkDestination: @Sendable (URL) throws -> Void = { destination in
      if let linkedSource, PortfolioStore.refersToSameFile(linkedSource, destination) {
        throw LinkedPortfolioFile.LinkedError.conflict
      }
    }
    return DatabaseBackupRequest({ destination in
      try checkDestination(destination)
      try Self.writeDatabaseBackup(store, to: destination)
    }, inBackground: { destination in
      guard !Task.isCancelled, self.requireLocalSaveFinished(), self.requireCurrentDocument(expected) else {
        throw StoreError.conflict
      }
      try await self.writer.write(to: location) { store in
        guard try store.info().revision == expected.revision else { throw StoreError.conflict }
        try checkDestination(destination)
        try Self.writeDatabaseBackup(store, to: destination)
      }
    })
  }

  private nonisolated static func writeDatabaseBackup(_ store: PortfolioStore, to destination: URL) throws {
    #if os(macOS)
    if LinkedPortfolioFile.usesAppSandbox {
      guard !PortfolioStore.refersToSameFile(store.url, destination) else {
        throw StoreError.sqlite("Die Sicherung verweist auf dieselbe Datenbankdatei.")
      }
      // The save panel grants access to the selected file. SQLite needs its journal
      // in the same directory while it writes, so stage the database inside the sandbox.
      let files = FileManager.default
      let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
      try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      defer { try? files.removeItem(at: folder) }
      let staging = folder.appendingPathComponent("Backup.sqlite")
      try store.backup(to: staging)
      try Data(contentsOf: staging, options: .mappedIfSafe).write(to: destination, options: .atomic)
      try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
      return
    }
    #endif
    try store.backup(to: destination)
  }

  private func cancelDocumentWork() {
    writer.reset()
    documentIdentity = UUID()
    pendingImportDrafts.removeAll()
    model?.cancelDocumentOperations?()
  }
  private func apply(_ loaded: LoadedPortfolio) {
    revision = loaded.info.revision
    document = loaded.document
    if !reportScopeSelection.exists(in: document) { reportScopeSelection = .client }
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
    _ url: URL,
    prepareFile: @escaping @Sendable (PortfolioFileCopy.CancellationCheck) throws -> Void = { _ in }
  ) async throws -> sending PreparedDatabaseOpen {
    let cancellation = PortfolioFileCopyCancellation()
    return try await withTaskCancellationHandler {
      try await prepareDatabase {
        try cancellation.check()
        try prepareFile(cancellation.check)
        try cancellation.check()
        return try PortfolioStore.openExisting(url)
      }
    } onCancel: {
      cancellation.cancel()
    }
  }

  private nonisolated static func prepareDatabase(
    _ openStore: @escaping @Sendable () throws -> PortfolioStore
  ) async throws -> sending PreparedDatabaseOpen {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let store = try openStore()
          let loaded = try LoadedPortfolio(store: store)
          continuation.resume(returning: PreparedDatabaseOpen(store: store, loaded: loaded))
        } catch { continuation.resume(throwing: error) }
      }
    }
  }

  package func activatePreparedDatabase(_ prepared: consuming PreparedDatabaseOpen, replacing entry: RecentPortfolio?) {
    activate(prepared.store, loaded: prepared.loaded, replacing: entry)
  }

  private nonisolated static func prepareLinkedOpen(
    _ source: URL, bookmark: Data?, directory: URL
  ) async throws -> sending (LinkedPortfolioFile, PreparedDatabaseOpen) {
    let cancellation = PortfolioFileCopyCancellation()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
          do {
            try cancellation.check()
            let link = try LinkedPortfolioFile.open(source, bookmark: bookmark, dataDirectory: directory,
              checkCancellation: cancellation.check)
            do {
              let store = try PortfolioStore.openExisting(link.workingFile)
              let loaded = try LoadedPortfolio(store: store)
              try LedgerCommands.validate(loaded.document)
              try cancellation.check()
              continuation.resume(returning: (link, PreparedDatabaseOpen(store: store, loaded: loaded)))
            } catch {
              link.discardIfSynced()
              throw error
            }
          } catch { continuation.resume(throwing: error) }
        }
      }
    } onCancel: {
      cancellation.cancel()
    }
  }

  package func openLinkedDatabase(_ url: URL, bookmark: Data? = nil,
                                  replacing entry: RecentPortfolio? = nil) async throws {
    guard !isOpeningDatabase, confirmLeavingDatabase() else { return }
    isOpeningDatabase = true
    defer { isOpeningDatabase = false }
    try await activateLinkedDatabase(url, bookmark: bookmark, replacing: entry,
      expected: DocumentStamp(self), confirmedDrafts: pendingImportDrafts)
  }

  private func activateLinkedDatabase(
    _ url: URL, bookmark: Data?, replacing entry: RecentPortfolio?,
    expected: DocumentStamp, confirmedDrafts: Set<UUID>
  ) async throws {
    let (link, prepared) = try await Self.prepareLinkedOpen(url, bookmark: bookmark, directory: dataDirectory)
    guard canFinishOpening(expected, confirmedDrafts: confirmedDrafts) else {
      link.discardIfSynced()
      return
    }
    activate(prepared.store, loaded: prepared.loaded, replacing: entry, link: link)
  }

  private func canFinishOpening(_ expected: DocumentStamp, confirmedDrafts: Set<UUID>) -> Bool {
    guard !Task.isCancelled, expected.identity == documentIdentity else { return false }
    guard expected.revision == revision else {
      error = L10n.text("The portfolio changed while you were choosing a file or confirming the action. Please start again.")
      return false
    }
    guard requireLinkedWriteFinished() else { return false }
    if pendingImportDrafts.isSubset(of: confirmedDrafts) { return true }
    return confirmLeavingDatabase() && expected == DocumentStamp(self) && !Task.isCancelled
  }

  private func markLinkedWrite() throws { try linkedFile?.markPending() }

  package var canRetryLinkedWrite: Bool {
    !isSavingPortfolio && linkedWrite == nil && linkedFile?.hasPendingChanges == true
  }

  package func retryLinkedWrite() {
    guard canRetryLinkedWrite else { return }
    queueLinkedWrite()
  }

  private func queueLinkedWrite() {
    guard canRetryLinkedWrite else { return }
    isPublishingLinkedFile = true
    linkedFileStatus = L10n.text("Saving to linked file…")
    linkedWrite = Task {
      defer {
        linkedWrite = nil
        isPublishingLinkedFile = false
      }
      while let link = linkedFile, let location = store?.location {
        let savedRevision = revision
        do {
          let updated = try await Task.detached(priority: .utility) { [writer] in
            let signposter = OSSignposter(subsystem: "Cockpit", category: "Portfolio Persistence")
            let interval = signposter.beginInterval("Publish Linked Portfolio")
            defer { signposter.endInterval("Publish Linked Portfolio", interval) }
            return try await link.publish(using: writer, location: location)
          }.value
          guard linkedFile?.workingFile == link.workingFile else { return }
          linkedFile = updated
          var catalogChanged = false
          defer { if catalogChanged { saveRecentPortfolios() } }
          if let index = recentPortfolios.firstIndex(where: { $0.url == activeDatabaseURL }),
            recentPortfolios[index].linkedBookmark != updated.bookmark
          {
            recentPortfolios[index].linkedBookmark = updated.bookmark
            catalogChanged = true
          }
          // The local transaction can already have committed before its result reaches the UI.
          // Leave its recovery marker in place until that save publishes its new revision.
          if isSavingPortfolio { return }
          if revision == savedRevision {
            try updated.clearPending()
            let previousCount = recentPortfolios.count
            recentPortfolios.removeAll { $0.url == updated.workingFile }
            catalogChanged = catalogChanged || recentPortfolios.count != previousCount
            linkedFileStatus = L10n.text("Saved to linked file")
            return
          }
        } catch {
          guard linkedFile?.workingFile == link.workingFile else { return }
          linkedFileStatus = L10n.text("Changes kept on this device")
          self.error = L10n.text("Could not update the linked file: %@. Your edits are available under Recent portfolios as recovered changes.",
            error.localizedDescription)
          addLinkedRecovery(link.recovery)
          return
        }
      }
    }
  }

  private func addLinkedRecovery(_ recovery: RecentPortfolio?) {
    if let recovery, !recentPortfolios.contains(where: { $0.id == recovery.id }) {
      recentPortfolios.insert(recovery, at: 0)
    }
  }

  private func releaseLinkedFile() {
    let old = linkedFile
    linkedFile = nil
    linkedFileStatus = nil
    old?.discardIfSynced()
    addLinkedRecovery(old?.recovery)
  }

  private func activate(_ candidate: PortfolioStore, replacing entry: RecentPortfolio?) throws {
    activate(candidate, loaded: try LoadedPortfolio(store: candidate), replacing: entry)
  }

  private func activate(_ candidate: PortfolioStore, loaded: LoadedPortfolio, replacing entry: RecentPortfolio?,
                        link: LinkedPortfolioFile? = nil) {
    databaseReady = false
    cancelDocumentWork()
    stopPlanClock()
    store = candidate
    releaseLinkedFile()
    linkedFile = link
    if link != nil { linkedFileStatus = L10n.text("Linked file") }
    activeDatabaseURL = link?.source.standardizedFileURL ?? candidate.url
    selectedPortfolioId = nil
    selection = .overview
    overview = nil
    marketDataFreshness = nil
    marketDataActivity = MarketDataActivity.load(database: activeDatabaseURL ?? candidate.url, directory: dataDirectory)
    error = nil
    apply(loaded)
    rememberOpened(activeDatabaseURL ?? candidate.url, replacing: entry, bookmark: link?.bookmark)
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
    guard requireLocalSaveFinished() else { return }
    databaseReady = false
    cancelDocumentWork()
    stopPlanClock()
    store = nil
    releaseLinkedFile()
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
  private func rememberOpened(_ url: URL, replacing entry: RecentPortfolio?, bookmark: Data? = nil) {
    guard catalog != nil else { return }
    let duplicate = recentPortfolios.first { PortfolioStore.refersToSameFile($0.url, url) }
    var opened = RecentPortfolio(url: url, name: projectName, lastOpenedAt: Date())
    opened.id = entry?.id ?? duplicate?.id ?? opened.id
    opened.linkedBookmark = bookmark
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
  private func retainActiveDatabase(_ url: URL, replacing entry: RecentPortfolio?) -> Bool {
    if databaseReady, let activeDatabaseURL,
      PortfolioStore.refersToSameFile(activeDatabaseURL, url)
    {
      if linkedFile == nil, let location = store?.location, (try? location.requireCurrentFile()) == nil {
        return false
      }
      error = nil
      rememberOpened(activeDatabaseURL, replacing: entry, bookmark: linkedFile?.bookmark)
      return true
    }
    return false
  }

  package func openDatabase(_ url: URL, replacing entry: RecentPortfolio? = nil) async {
    guard !isOpeningDatabase, !retainActiveDatabase(url, replacing: entry), confirmLeavingDatabase()
    else { return }
    let expected = DocumentStamp(self)
    let confirmedDrafts = pendingImportDrafts
    isOpeningDatabase = true
    error = nil
    defer { isOpeningDatabase = false }
    do {
    #if os(macOS)
      let bookmark = entry == nil ? recentPortfolios.first { $0.url == url.standardizedFileURL }?.linkedBookmark : nil
      if bookmark != nil || LinkedPortfolioFile.isCloudFile(url)
        || (LinkedPortfolioFile.usesAppSandbox && !isInsideDataDirectory(url))
      {
        try await activateLinkedDatabase(url, bookmark: bookmark, replacing: entry,
          expected: expected, confirmedDrafts: confirmedDrafts)
        return
      }
    #endif
      let prepared = try await Self.prepareDatabaseOpen(url)
      guard canFinishOpening(expected, confirmedDrafts: confirmedDrafts) else { return }
      activatePreparedDatabase(prepared, replacing: entry)
    } catch {
      if !Task.isCancelled, expected == DocumentStamp(self) { self.error = error.localizedDescription }
    }
  }

  #if os(macOS)
  package static var usesAppSandbox: Bool { LinkedPortfolioFile.usesAppSandbox }

  /// SQLite needs to access its sidecar files. Store builds use the app's own directory
  /// for direct database connections and the linked-file workflow for external files.
  private func isInsideDataDirectory(_ url: URL) -> Bool {
    let root = dataDirectory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    return url.resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with: root)
  }
  #endif

  /// Synchronous setup for deterministic previews that have no live UI yet.
  package func openPreviewDatabase(_ url: URL) {
    do { try activate(PortfolioStore.openExisting(url), replacing: nil) } catch {
      self.error = error.localizedDescription
    }
  }
  package func createDatabase(_ url: URL) async {
    guard !Task.isCancelled, !isOpeningDatabase else { return }
    let expected = DocumentStamp(self)
    guard confirmLeavingDatabase(), !Task.isCancelled, !isOpeningDatabase,
      expected == DocumentStamp(self), requireLinkedWriteFinished()
    else { return }
    #if os(macOS)
    if LinkedPortfolioFile.usesAppSandbox && !isInsideDataDirectory(url) {
      error = L10n.text("Create the portfolio in Cockpit’s Portfolios folder. You can then save a backup anywhere you choose.")
      return
    }
    if LinkedPortfolioFile.isCloudFile(url) || LinkedPortfolioFile.isCloudFile(url.deletingLastPathComponent()) {
      error = L10n.text("Create the portfolio locally, export a backup to iCloud Drive, then open that file.")
      return
    }
    #endif
    isOpeningDatabase = true
    isSavingPortfolio = true
    error = nil
    defer {
      isSavingPortfolio = false
      isOpeningDatabase = false
    }
    do {
      let prepared = try await Self.prepareDatabase { try Self.createStore(at: url) }
      // Creation has committed. Finish opening even if the caller was canceled.
      activatePreparedDatabase(prepared, replacing: nil)
    } catch { self.error = error.localizedDescription }
  }

  #if DEBUG
  package func createPreviewDatabase(_ url: URL) {
    do { try activate(Self.createStore(at: url), replacing: nil) }
    catch { self.error = error.localizedDescription }
  }
  #endif

  private nonisolated static func createStore(at url: URL) throws -> PortfolioStore {
    let store = try PortfolioStore.createNew(url)
    try store.save(
      PortfolioDocument(), name: url.deletingPathExtension().lastPathComponent,
      description: "Neues Vermögen", recordHistory: false)
    return store
  }
  @discardableResult package func reload() -> Bool {
    guard let store, requireLocalSaveFinished() else { return false }
    do {
      apply(try LoadedPortfolio(store: store))
      updateRecentPortfolioName()
      return true
    } catch {
      endDatabaseSession()
      self.error = error.localizedDescription
      return false
    }
  }

  private func updateRecentPortfolioName() {
    if let index = recentPortfolios.firstIndex(where: { $0.url == activeDatabaseURL }),
      recentPortfolios[index].name != projectName {
      recentPortfolios[index].name = projectName
      saveRecentPortfolios()
    }
  }
  @discardableResult package func saveDocument(
    _ updated: PortfolioDocument, description: String = "Änderung", statusMessage: String? = nil
  ) -> Bool {
    guard requireLocalSaveFinished() else { return false }
    guard databaseReady, let store else {
      error = L10n.text("The database is unavailable.")
      return false
    }
    do {
      let saved = try Self.persistChange(updated, name: projectName, description: description,
        expectedRevision: revision, store: store, linkedFile: linkedFile, replacesDocument: false)
      applySavedChange(saved, statusMessage: statusMessage ?? L10n.legacyText(description))
      if saved != nil { queueLinkedWrite() }
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  @discardableResult package func saveDocumentInBackground(
    _ updated: PortfolioDocument, description: String, statusMessage: String? = nil, expected: DocumentStamp
  ) async -> Bool {
    await persistInBackground(updated, name: projectName, description: description,
      statusMessage: statusMessage, expected: expected, replacesDocument: false)
  }

  @discardableResult package func commitReplacementInBackground(
    _ updated: PortfolioDocument, name: String, description: String, expected: DocumentStamp
  ) async -> Bool {
    guard requireLinkedWriteFinished() else { return false }
    return await persistInBackground(updated, name: name, description: description,
      statusMessage: nil, expected: expected, replacesDocument: true)
  }

  private func requireLocalSaveFinished() -> Bool {
    guard !isSavingPortfolio else {
      error = L10n.text("Wait for the portfolio update to finish, then try again.")
      return false
    }
    return true
  }

  private struct SavedChange: Sendable {
    let document: PortfolioDocument
    let name: String
    let revision: Int64
    let history: [HistoryEntry]
    let canRedo: Bool
    let historyError: String?
    let replacesDocument: Bool
  }

  private nonisolated static func persistChange(
    _ updated: PortfolioDocument, name: String, description: String, expectedRevision: Int64,
    store: PortfolioStore, linkedFile: LinkedPortfolioFile?, replacesDocument: Bool
  ) throws -> SavedChange? {
    let signposter = OSSignposter(subsystem: "Cockpit", category: "Portfolio Persistence")
    let interval = signposter.beginInterval("Save Portfolio")
    defer { signposter.endInterval("Save Portfolio", interval) }
    try validatePortfolioGroupReferences(updated)
    try validateChartProfileReferences(updated)
    let displayed = replacesDocument ? try hydrateLegacyMetadata(updated) : updated
    let savedRevision = try store.save(updated, name: name, description: description,
      expectedRevision: expectedRevision, beforeWrite: { try linkedFile?.markPending() })
    guard savedRevision != expectedRevision else { return nil }
    do {
      return SavedChange(document: displayed, name: name, revision: savedRevision,
        history: try store.history(), canRedo: try store.canRedo(), historyError: nil,
        replacesDocument: replacesDocument)
    } catch {
      // The transaction has committed. A later history read must not report the save as failed.
      return SavedChange(document: displayed, name: name, revision: savedRevision,
        history: [], canRedo: false, historyError: error.localizedDescription, replacesDocument: replacesDocument)
    }
  }

  private func persistInBackground(
    _ updated: PortfolioDocument, name: String, description: String, statusMessage: String?,
    expected: DocumentStamp, replacesDocument: Bool
  ) async -> Bool {
    guard !Task.isCancelled, requireLocalSaveFinished(), requireCurrentDocument(expected),
      let location = store?.location else { return false }
    let link = linkedFile
    isSavingPortfolio = true
    defer {
      isSavingPortfolio = false
      queueLinkedWrite()
    }
    do {
      let saved = try await writer.write(to: location) { store in
        try Self.persistChange(updated, name: name, description: description,
          expectedRevision: expected.revision, store: store, linkedFile: link, replacesDocument: replacesDocument)
      }
      guard documentIdentity == expected.identity else { return false }
      // A committed transaction must also update the session if its caller was canceled.
      applySavedChange(saved, statusMessage: statusMessage ?? L10n.legacyText(description))
      return true
    } catch {
      if documentIdentity == expected.identity { self.error = error.localizedDescription }
      return false
    }
  }

  private func applySavedChange(_ saved: SavedChange?, statusMessage: String) {
    error = nil
    status = statusMessage
    guard let saved else { return }
    if saved.replacesDocument {
      cancelDocumentWork()
      marketDataActivity = MarketDataActivity()
      saveMarketDataActivity()
      projectName = saved.name
      updateRecentPortfolioName()
    }
    revision = saved.revision
    document = saved.document
    history = saved.history
    redoAvailable = saved.canRedo
    if let historyError = saved.historyError {
      self.error = L10n.text(
        "The change was saved, but its history could not be loaded: %@",
        historyError)
    }
    if !reportScopeSelection.exists(in: document) { reportScopeSelection = .client }
    refresh()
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
    guard requireLocalSaveFinished() else { return }
    guard databaseReady, let store else {
      error = L10n.text("The database is unavailable.")
      return
    }
    do {
      try markLinkedWrite()
      try store.undo(expectedRevision: revision)
      guard reload() else { return }
      queueLinkedWrite()
      status = L10n.text("Last change undone")
    } catch { self.error = error.localizedDescription }
  }
  package func redo() {
    guard requireLocalSaveFinished() else { return }
    guard databaseReady, let store else {
      error = L10n.text("The database is unavailable.")
      return
    }
    do {
      try markLinkedWrite()
      try store.redo(expectedRevision: revision)
      guard reload() else { return }
      queueLinkedWrite()
      status = L10n.text("Change redone")
    } catch { self.error = error.localizedDescription }
  }
  package func moveHistoryInBackground(redo: Bool) async {
    guard !Task.isCancelled, requireLocalSaveFinished() else { return }
    guard databaseReady, let location = store?.location else {
      error = L10n.text("The database is unavailable.")
      return
    }
    let expected = DocumentStamp(self)
    let link = linkedFile
    isSavingPortfolio = true
    defer {
      isSavingPortfolio = false
      queueLinkedWrite()
    }
    do {
      let result: Result<LoadedPortfolio, Error> = try await writer.write(to: location) { store in
        try link?.markPending()
        if redo { try store.redo(expectedRevision: expected.revision) }
        else { try store.undo(expectedRevision: expected.revision) }
        return Result { try LoadedPortfolio(store: store) }
      }
      guard documentIdentity == expected.identity else { return }
      switch result {
      case .success(let loaded):
        error = nil
        apply(loaded)
        updateRecentPortfolioName()
        status = redo ? L10n.text("Change redone") : L10n.text("Last change undone")
      case .failure(let error):
        // The history write committed, but its snapshot could not be read.
        // Keep the recovery marker and close the session so it cannot display an old revision.
        isSavingPortfolio = false
        endDatabaseSession()
        self.error = error.localizedDescription
      }
    } catch {
      if documentIdentity == expected.identity { self.error = error.localizedDescription }
    }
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
    guard requireLocalSaveFinished(), requireCurrentDocument(expected), let store else { return false }
    do {
      let saved = try Self.persistChange(replacement, name: name, description: description,
        expectedRevision: expected.revision, store: store, linkedFile: linkedFile, replacesDocument: true)
      applySavedChange(saved, statusMessage: L10n.legacyText(description))
      if saved != nil { queueLinkedWrite() }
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
      document: imported, url: url, expected: stamp, replacesData: hasDataReplacedByXML(current))
  }

  // Rates carry over. Warnings and format versions alone do not represent saved user choices.
  private nonisolated static func hasDataReplacedByXML(_ document: PortfolioDocument) -> Bool {
    document.rawXml != nil || document.baseCurrency != PortfolioDocument().baseCurrency
      || !document.securities.isEmpty || !document.accounts.isEmpty || !document.portfolios.isEmpty
      || !document.transactions.isEmpty || document.realEstate?.isEmpty == false
      || !document.watchlists.isEmpty || !document.taxonomies.isEmpty || !document.dashboards.isEmpty
      || !document.plans.isEmpty || document.chartProfiles?.isEmpty == false
      || document.portfolioGroups?.isEmpty == false || document.properties?.isEmpty == false
      || document.securityAttributeDefinitions?.isEmpty == false
  }

  @discardableResult package func applyXMLImport(_ request: XMLImportRequest) -> Bool {
    let imported = request.document
    guard commitReplacement(
      imported, name: request.url.deletingPathExtension().lastPathComponent,
      description: "PP-XML importiert", expected: request.expected
    ) else { return false }
    finishXMLImport(imported)
    return true
  }

  @discardableResult package func applyXMLImportInBackground(_ request: XMLImportRequest) async -> Bool {
    guard await commitReplacementInBackground(request.document,
      name: request.url.deletingPathExtension().lastPathComponent,
      description: "PP-XML importiert", expected: request.expected) else { return false }
    finishXMLImport(request.document)
    return true
  }

  private func finishXMLImport(_ imported: PortfolioDocument) {
    status = L10n.text("Transactions imported: %@", String(imported.transactions.count))
    if imported.exchangeRates?.isEmpty != false
      && (imported.securities.contains { $0.currency != imported.baseCurrency }
        || imported.accounts.contains { $0.currency != imported.baseCurrency })
    {
      updateExchangeRates()
    }
  }

  package func importXML(_ url: URL) {
    do {
      let request = try prepareXMLImport(url)
      if request.replacesData, confirmXMLReplacement?(request.document, url) != true { return }
      applyXMLImport(request)
    } catch { self.error = error.localizedDescription }
  }

  package func importXMLInBackground(_ url: URL, expected: DocumentStamp) async {
    guard !Task.isCancelled, requireCurrentDocument(expected) else { return }
    do {
      let request = try await prepareXMLImportInBackground(url)
      guard !Task.isCancelled, requireCurrentDocument(expected) else { return }
      if request.replacesData, confirmXMLReplacement?(request.document, url) != true { return }
      await applyXMLImportInBackground(request)
    } catch {
      if !Task.isCancelled, expected == DocumentStamp(self) { self.error = error.localizedDescription }
    }
  }

  package func exportXML(_ url: URL) {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    do {
      guard document.realEstate?.isEmpty != false else {
        error = L10n.text("PP XML cannot preserve real estate data. Save a Cockpit backup instead.")
        return
      }
      try exportPortfolioXML(document).write(to: url, atomically: true, encoding: .utf8)
      status = L10n.text("PP XML exported")
    } catch let failure as PlanScheduleXMLExportError {
      error = L10n.text("PP XML cannot preserve the open and booked months of %@. Save a Cockpit backup instead.", failure.planName)
    } catch { self.error = error.localizedDescription }
  }
}
