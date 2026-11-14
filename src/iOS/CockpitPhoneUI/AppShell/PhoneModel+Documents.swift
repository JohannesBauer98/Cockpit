import AnalysisState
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

@MainActor extension PhoneModel {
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

  func withFileLoad(_ kind: FileLoad, operation: @escaping @MainActor () async throws -> Void) {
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
    guard canReplaceSession() else { return }
    do {
      let name = try WorkbenchFormat.validatedName(name)
      let safeName = name.replacingOccurrences(of: "/", with: "∕")
      let folder = session.dataDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
      session.createDatabase(folder.appendingPathComponent(safeName).appendingPathExtension("sqlite"))
    } catch { self.error = error.localizedDescription }
  }

  func loadSample() {
    guard let sampleURL, canReplaceSession() else { return }
    withFileLoad(.portfolio) {
      self.create(L10n.text("Example portfolio"))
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
      let prepared = try await DocumentSession.prepareDatabaseOpen(url) {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        try Self.copyStandaloneBackup(from: source, to: url)
      }
      guard self.canFinishOpening(identity) else { return }
      self.session.activatePreparedDatabase(prepared, replacing: entry)
      accepted = true
    }
  }

  private nonisolated static func copyStandaloneBackup(from source: URL, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: source, to: url)
    try validateStandaloneHeader(url)
    _ = try PortfolioStore.readBackup(url)
  }

  #if DEBUG
  func openSample() {
    guard let sampleURL else { return }
    create(L10n.text("Example portfolio"))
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

  func applyBackup(_ request: BackupRestoreRequest) -> Bool {
    guard canReplaceSession(), session.commitReplacement(request.document, name: request.name,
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

  func loadXMLRequest(_ url: URL) async throws {
    let request = try await session.prepareXMLImportInBackground(url)
    guard session.requireCurrentDocument(request.expected) else { return }
    acceptXMLRequest(request)
  }

  #if DEBUG
  func receiveXML(_ url: URL) {
    do { acceptXMLRequest(try session.prepareXMLImport(url)) }
    catch { self.error = error.localizedDescription }
  }
  #endif

  private func acceptXMLRequest(_ request: DocumentSession.XMLImportRequest) {
    if request.replacesData { xmlRequest = request }
    else { session.applyXMLImport(request) }
  }

}
