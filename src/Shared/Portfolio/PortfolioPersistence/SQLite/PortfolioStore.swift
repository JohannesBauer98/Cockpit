import CSQLite
import Darwin
import Foundation
import PortfolioCore

public struct StoreInfo: Sendable {
  public let name: String
  public let revision: Int64
}
public struct HistoryEntry: Identifiable, Sendable {
  public let id: Int64
  public let description: String
  public let createdAt: String
}
public enum StoreError: Error, LocalizedError {
  case sqlite(String)
  case invalidData, conflict, noHistory, noRedo, newerVersion, journalModeUnavailable
  public var errorDescription: String? {
    switch self {
    case .sqlite(let message): return "Datenbankfehler: \(message)"
    case .invalidData: return "Die Datenbank enthält ungültige Portfoliodaten."
    case .conflict: return "Das Portfolio wurde inzwischen geändert. Bitte neu laden."
    case .noHistory: return "Es ist keine Änderung zum Rückgängigmachen vorhanden."
    case .noRedo: return "Es ist keine Änderung zum Wiederholen vorhanden."
    case .journalModeUnavailable:
      return "Could not change the database journal mode. Close this portfolio in other apps and try again."
    case .newerVersion:
      return
        "Diese Datenbank wurde mit einer neueren App-Version erstellt. Bitte eine aktuelle Version verwenden."
    }
  }
}

package struct PortfolioStoreLocation: Equatable, Sendable {
  package let url: URL
  private let device: dev_t
  private let inode: ino_t

  fileprivate init(_ url: URL) throws {
    var file = stat()
    guard lstat(url.resolvingSymlinksInPath().path, &file) == 0,
      (file.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG)
    else { throw StoreError.conflict }
    self.url = url
    device = file.st_dev
    inode = file.st_ino
  }

  package func requireCurrentFile() throws {
    guard try Self(url) == self else { throw StoreError.conflict }
  }
}

/// The local SQLite database is authoritative. Each revision is committed atomically.
public final class PortfolioStore {
  private var db: OpaquePointer?
  // A hash-checked cache avoids reconstructing the physical tip on every save.
  // RowStorage verifies it against SQLite inside the write transaction.
  private var cachedRowState: RowStorage.State?
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  public let url: URL
  package private(set) var location: PortfolioStoreLocation?

  /// Opening a user-selected file must never initialize an unrelated database.
  public static func openExisting(_ url: URL) throws -> PortfolioStore {
    try PortfolioStore(url: url.resolvingSymlinksInPath(), openingExisting: true)
  }

  public static func refersToSameFile(_ lhs: URL, _ rhs: URL) -> Bool {
    guard lhs.isFileURL, rhs.isFileURL else { return false }
    let left = lhs.resolvingSymlinksInPath().standardizedFileURL
    let right = rhs.resolvingSymlinksInPath().standardizedFileURL
    if left.path == right.path { return true }
    var leftInfo = stat()
    var rightInfo = stat()
    return lstat(left.path, &leftInfo) == 0 && lstat(right.path, &rightInfo) == 0
      && leftInfo.st_dev == rightInfo.st_dev && leftInfo.st_ino == rightInfo.st_ino
  }

  /// Reserve the destination atomically; a new portfolio never overwrites a file.
  public static func createNew(_ url: URL) throws -> PortfolioStore {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let file = Darwin.open(url.path, O_CREAT | O_EXCL | O_RDWR, S_IRUSR | S_IWUSR)
    guard file >= 0 else {
      throw StoreError.sqlite(
        "Die neue Datei kann nicht angelegt werden. Bitte einen freien Dateinamen wählen.")
    }
    Darwin.close(file)
    return try PortfolioStore(url: url)
  }

  public convenience init(url: URL) throws {
    try self.init(url: url, openingExisting: false)
  }

  private init(url: URL, openingExisting: Bool) throws {
    self.url = url
    let directory = url.deletingLastPathComponent()
    let existingLocation: PortfolioStoreLocation?
    var existingFile = stat()
    let fileAlreadyExists = lstat(url.path, &existingFile) == 0
    if openingExisting {
      var file = stat()
      guard url.isFileURL, lstat(url.path, &file) == 0 else {
        throw StoreError.sqlite("Die Cockpit-Datei ist nicht erreichbar.")
      }
      guard (file.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
        throw StoreError.sqlite("Der gewählte Pfad verweist auf keine reguläre Datei.")
      }
      guard access(url.path, R_OK | W_OK) == 0 else {
        throw StoreError.sqlite("Die Cockpit-Datei muss lesbar und beschreibbar sein.")
      }
      guard access(directory.path, W_OK | X_OK) == 0 else {
        throw StoreError.sqlite("Der Ordner der Cockpit-Datei muss beschreibbar sein.")
      }
      existingLocation = try PortfolioStoreLocation(url)
    } else {
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      existingLocation = nil
    }
    try SQLiteResourcePolicy.validateFiles(
      at: url, requireMainFile: fileAlreadyExists || openingExisting)
    let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
      | (openingExisting ? 0 : SQLITE_OPEN_CREATE)
    guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK else {
      let message = failure()
      sqlite3_close(db)
      db = nil
      throw message
    }
    do {
      try SQLiteResourcePolicy.applyConnectionLimits(db)
      try SQLiteResourcePolicy.validateFiles(at: url, requireMainFile: true)
      let openedLocation = try PortfolioStoreLocation(url)
      if let existingLocation, openedLocation != existingLocation { throw StoreError.conflict }
      location = openedLocation
      guard sqlite3_db_readonly(db, "main") == 0 else {
        throw StoreError.sqlite("SQLite kann die Cockpit-Datei nur lesen.")
      }
      sqlite3_busy_timeout(db, 5000)
      let version = try PortfolioSchema.readVersion(db)
      if version > 0 { try validateExistingSchema(version: version) }
      else if openingExisting { throw StoreError.invalidData }
      try enableRollbackJournal()
      try execute("PRAGMA foreign_keys=ON")
      if version < PortfolioSchema.currentVersion { try migrate() }
      else { try execute("BEGIN IMMEDIATE; ROLLBACK;") }
      if !openingExisting {
        if try scalar("SELECT count(*) FROM project") == 0 {
          try save(
            PortfolioDocument(), name: "Mein Vermögen", description: "Initialisiert",
            recordHistory: false)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
      }
    } catch {
      sqlite3_close(db)
      db = nil
      throw error
    }
  }
  deinit { sqlite3_close(db) }

  private func migrate() throws {
    try execute("BEGIN IMMEDIATE")
    var migrated = false
    do {
      // Another instance may have migrated the file while this connection waited.
      let version = try PortfolioSchema.readVersion(db)
      if version < PortfolioSchema.currentVersion {
        try execute(PortfolioSchema.legacyTablesSQL)
        try execute(RowStorage.schema)
        if try scalar("SELECT count(*) FROM project") != 0 {
          let current = try SnapshotBlocks(db: db).read(projectBlob())
          try LedgerCommands.validate(current)
          if version < 4 {
            try materializeHistory(.history, from: current)
            try materializeHistory(.redo, from: current)
          }
          // Build intervals chronologically. With no redo the physical tip
          // must be the current document, not the oldest undo target.
          try migrateHistory(.history, ascending: true)
          let stmt = try prepare("UPDATE project SET document=? WHERE id=1")
          defer { sqlite3_finalize(stmt) }
          try bind(stmt, 1, storeSnapshot(current))
          try step(stmt)
          try migrateHistory(.redo, ascending: false)
        }
        try execute("DROP TABLE IF EXISTS snapshot_parts; DROP TABLE IF EXISTS snapshot_blocks;")
        for version in 1...PortfolioSchema.currentVersion {
          try execute("INSERT OR IGNORE INTO schema_migrations VALUES(\(version),datetime('now'))")
        }
        try collectUnreferencedSnapshots()
        migrated = version > 0
      }
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
    // Compaction is optional after a committed migration. If SQLite is busy
    // or disk space is tight, free pages remain available for later saves.
    if migrated, let free = try? scalar("PRAGMA freelist_count"), free >= 256,
      let pages = try? scalar("PRAGMA page_count"), free >= pages / 3
    {
      try? execute("VACUUM")
    }
  }

  private func storeSnapshot(_ document: PortfolioDocument) throws -> Data {
    let json = try encodeSnapshotJSON(document)
    let reference = RowStorage.reference(to: json)
    try storeRows(document, reference: reference)
    return reference
  }

  private func storeRows(_ document: PortfolioDocument, reference: Data) throws {
    if let saved = try RowStorage(db: db).store(document, reference: reference, cached: cachedRowState) {
      cachedRowState = saved
    }
  }

  // Legacy v3 deltas depend on the adjacent newer state. Materialize them
  // transactionally before replaying history in chronological order, keeping
  // only one full document in memory at a time.
  private func materializeHistory(_ table: HistoryTable, from current: PortfolioDocument) throws {
    let rows = try prepare("SELECT id FROM \(table.rawValue) ORDER BY id DESC")
    defer { sqlite3_finalize(rows) }
    var ids: [Int64] = []
    var status = sqlite3_step(rows)
    while status == SQLITE_ROW {
      ids.append(sqlite3_column_int64(rows, 0))
      status = sqlite3_step(rows)
    }
    guard status == SQLITE_DONE else { throw failure() }
    var adjacent = current
    for id in ids {
      let read = try prepare("SELECT document FROM \(table.rawValue) WHERE id=?")
      defer { sqlite3_finalize(read) }
      sqlite3_bind_int64(read, 1, id)
      guard sqlite3_step(read) == SQLITE_ROW else { throw failure() }
      let blob = try SQLiteResourcePolicy.blob(read, 0)
      sqlite3_reset(read)
      if blob.starts(with: HistoryDelta.magic) {
        let delta: HistoryDelta
        do { delta = try JSONDecoder().decode(HistoryDelta.self, from: blob.dropFirst(HistoryDelta.magic.count)) }
        catch { throw StoreError.invalidData }
        adjacent = try delta.applying(to: adjacent)
      } else {
        adjacent = try SnapshotBlocks(db: db).read(blob)
      }
      try LedgerCommands.validate(adjacent)
      let update = try prepare("UPDATE \(table.rawValue) SET document=? WHERE id=?")
      defer { sqlite3_finalize(update) }
      let packed = packSnapshotBlock(try encodeSnapshotJSON(adjacent))
      try bind(update, 1, packed.first == 0 ? Data(packed.dropFirst()) : packed)
      sqlite3_bind_int64(update, 2, id)
      try step(update)
    }
  }

  private func migrateHistory(_ table: HistoryTable, ascending: Bool) throws {
    let sql = RowSQL(db)
    var ids: [Int64] = []
    try sql.rows("SELECT id FROM \(table.rawValue) ORDER BY id \(ascending ? "ASC" : "DESC")") {
      ids.append(sqlite3_column_int64($0, 0))
    }
    for id in ids {
      var document: PortfolioDocument?
      try sql.rows("SELECT document FROM \(table.rawValue) WHERE id=?", [.integer(id)]) {
        document = try SnapshotBlocks(db: db).read(SQLiteResourcePolicy.blob($0, 0))
      }
      guard let document else { throw StoreError.invalidData }
      try LedgerCommands.validate(document)
      let reference = try storeSnapshot(document)
      try sql.run("UPDATE \(table.rawValue) SET document=? WHERE id=?", [.blob(reference), .integer(id)])
    }
  }

  private func validateExistingSchema(version: Int64) throws {
    var tables = ["'project'", "'history'"]
    if version >= 2 { tables.append("'redo_history'") }
    if version == 4 { tables += ["'snapshot_blocks'", "'snapshot_parts'"] }
    if version >= 5 { tables += ["'row_states'", "'document_fields'", "'quote_series'", "'quote_days'", "'quote_values'"] }
    let count = try scalar(
      "SELECT count(*) FROM sqlite_master WHERE type='table' AND name IN (\(tables.joined(separator: ",")))")
    guard count == tables.count else { throw StoreError.invalidData }
    let project = try prepare("SELECT updated_at FROM project LIMIT 0")
    sqlite3_finalize(project)
    let history = try prepare("SELECT id,description,created_at,document,name FROM history LIMIT 0")
    sqlite3_finalize(history)
    if version >= 2 {
      let redo = try prepare("SELECT id,description,created_at,document,name FROM redo_history LIMIT 0")
      sqlite3_finalize(redo)
    }
    try validateStoredResources(version: version)
    try LedgerCommands.validate(snapshot().document)
  }

  private func validateStoredResources(version: Int64) throws {
    let project = try prepare("SELECT id,document,name,updated_at FROM project LIMIT 2")
    defer { sqlite3_finalize(project) }
    guard sqlite3_step(project) == SQLITE_ROW, sqlite3_column_int64(project, 0) == 1 else {
      throw StoreError.invalidData
    }
    _ = try SQLiteResourcePolicy.blobByteCount(project, 1)
    _ = try SQLiteResourcePolicy.textByteCount(
      project, 2, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes)
    _ = try SQLiteResourcePolicy.textByteCount(
      project, 3, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes)
    guard sqlite3_step(project) == SQLITE_DONE else { throw StoreError.invalidData }

    var metadataBytes = 0
    let historyCount = try validateHistoryResources(.history, metadataBytes: &metadataBytes)
    let redoCount: Int
    if version >= 2 {
      redoCount = try validateHistoryResources(.redo, metadataBytes: &metadataBytes)
    } else { redoCount = 0 }
    guard historyCount + redoCount <= SQLiteResourcePolicy.maximumHistoryEntries,
      metadataBytes <= SQLiteResourcePolicy.maximumHistoryMetadataBytes
    else { throw StoreError.invalidData }
  }

  private func validateHistoryResources(
    _ table: HistoryTable, metadataBytes: inout Int
  ) throws -> Int {
    let limit = SQLiteResourcePolicy.maximumHistoryEntries + 1
    let statement = try prepare(
      "SELECT description,created_at,document,name FROM \(table.rawValue) LIMIT \(limit)")
    defer { sqlite3_finalize(statement) }
    var rows = 0
    var status = sqlite3_step(statement)
    while status == SQLITE_ROW {
      rows += 1
      guard rows <= SQLiteResourcePolicy.maximumHistoryEntries else {
        throw StoreError.invalidData
      }
      for column: Int32 in [0, 1, 3] {
        let count = try SQLiteResourcePolicy.textByteCount(
          statement, column, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes)
        guard count <= SQLiteResourcePolicy.maximumHistoryMetadataBytes - metadataBytes
        else { throw StoreError.invalidData }
        metadataBytes += count
      }
      _ = try SQLiteResourcePolicy.blobByteCount(statement, 2)
      status = sqlite3_step(statement)
    }
    guard status == SQLITE_DONE else { throw failure() }
    return rows
  }

  private func enableRollbackJournal() throws {
    // SQLite merges the committed WAL before switching modes. Do not delete
    // sidecars or proceed if another connection prevents the conversion.
    let statement = try prepare("PRAGMA journal_mode=DELETE")
    defer { sqlite3_finalize(statement) }
    let status = sqlite3_step(statement)
    if status == SQLITE_BUSY || status == SQLITE_LOCKED {
      throw StoreError.journalModeUnavailable
    }
    guard status == SQLITE_ROW else { throw failure() }
    guard string(statement, 0) == "delete" else { throw StoreError.journalModeUnavailable }
  }

  public func info() throws -> StoreInfo {
    let stmt = try prepare("SELECT name,revision FROM project WHERE id=1")
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { throw StoreError.invalidData }
    return StoreInfo(
      name: try SQLiteResourcePolicy.text(
        stmt, 0, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes),
      revision: sqlite3_column_int64(stmt, 1))
  }
  public func read() throws -> PortfolioDocument {
    try snapshot().document
  }
  private func projectBlob() throws -> Data {
    let stmt = try prepare("SELECT document FROM project WHERE id=1")
    defer { sqlite3_finalize(stmt) }
    let result = sqlite3_step(stmt)
    guard result == SQLITE_ROW else {
      if result != SQLITE_DONE { throw failure() }
      throw StoreError.invalidData
    }
    return try SQLiteResourcePolicy.blob(stmt, 0)
  }
  /// One SQL statement keeps the document and its optimistic-lock revision together.
  public func snapshot() throws -> (document: PortfolioDocument, info: StoreInfo) {
    let stmt = try prepare("SELECT document,name,revision FROM project WHERE id=1")
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { throw StoreError.invalidData }
    let reference = try SQLiteResourcePolicy.blob(stmt, 0)
    let document = try SnapshotBlocks(db: db).read(reference)
    if cachedRowState == nil, reference.starts(with: RowStorage.magic) {
      cachedRowState = RowStorage.State(reference: reference, document: document)
    }
    return (
      document,
      StoreInfo(
        name: try SQLiteResourcePolicy.text(
          stmt, 1, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes),
        revision: sqlite3_column_int64(stmt, 2))
    )
  }
  @discardableResult public func save(
    _ document: PortfolioDocument, name: String, description: String = "Änderung",
    recordHistory: Bool = true, expectedRevision: Int64? = nil
  ) throws -> Int64 {
    try save(document, name: name, description: description, recordHistory: recordHistory,
      expectedRevision: expectedRevision, beforeWrite: {})
  }

  @discardableResult package func save(
    _ document: PortfolioDocument, name: String, description: String,
    recordHistory: Bool = true, expectedRevision: Int64?,
    beforeWrite: () throws -> Void
  ) throws -> Int64 {
    try validateMetadata(name, description)
    try LedgerCommands.validate(document)
    let json = try encodeSnapshotJSON(document)
    let reference = RowStorage.reference(to: json)
    try execute("BEGIN IMMEDIATE")
    do {
      let exists = try scalar("SELECT count(*) FROM project") != 0
      let old = exists ? try info() : StoreInfo(name: name, revision: 0)
      try requireRevision(expectedRevision, actual: old.revision)
      let previous = exists ? try projectBlob() : nil
      if previous == reference && old.name == name {
        try execute("COMMIT")
        return old.revision
      }
      try beforeWrite()
      if let previous, recordHistory {
        try record(.history, description: description, name: old.name, reference: previous)
      }
      try storeRows(document, reference: reference)
      let revision = try writeProject(reference, name: name, previousRevision: old.revision)
      try pruneHistory()
      try execute("DELETE FROM redo_history")
      try collectUnreferencedSnapshots()
      try execute("COMMIT")
      return revision
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }
  private func requireRevision(_ expected: Int64?, actual: Int64) throws {
    if let expected, expected != actual { throw StoreError.conflict }
  }
  private func writeProject(
    _ reference: Data, name: String, previousRevision: Int64
  ) throws -> Int64 {
    let revision = previousRevision + 1
    let stmt = try prepare("INSERT OR REPLACE INTO project VALUES(1,?,?,?,?)")
    defer { sqlite3_finalize(stmt) }
    bind(stmt, 1, name)
    sqlite3_bind_int64(stmt, 2, revision)
    try bind(stmt, 3, reference)
    bind(stmt, 4, ISO8601DateFormatter().string(from: Date()))
    try step(stmt)
    return revision
  }
  private func pruneHistory() throws {
    try execute(
      "DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY id DESC LIMIT 30)")
  }

  private enum HistoryTable: String { case history, redo = "redo_history" }

  private func record(_ table: HistoryTable, description: String, name: String, reference: Data) throws {
    try validateMetadata(name, description)
    let stmt = try prepare(
      "INSERT INTO \(table.rawValue)(description,created_at,document,name) VALUES(?,?,?,?)")
    defer { sqlite3_finalize(stmt) }
    bind(stmt, 1, description)
    bind(stmt, 2, ISO8601DateFormatter().string(from: Date()))
    try bind(stmt, 3, reference)
    bind(stmt, 4, name)
    try step(stmt)
  }

  private func collectUnreferencedSnapshots() throws {
    try RowStorage(db: db).collect()
  }
  public func history() throws -> [HistoryEntry] {
    let limit = SQLiteResourcePolicy.maximumHistoryEntries + 1
    let stmt = try prepare(
      "SELECT id,description,created_at FROM history ORDER BY id DESC LIMIT \(limit)")
    defer { sqlite3_finalize(stmt) }
    var result: [HistoryEntry] = []
    result.reserveCapacity(SQLiteResourcePolicy.maximumHistoryEntries)
    var status = sqlite3_step(stmt)
    while status == SQLITE_ROW {
      guard result.count < SQLiteResourcePolicy.maximumHistoryEntries else {
        throw StoreError.invalidData
      }
      result.append(
        HistoryEntry(
          id: sqlite3_column_int64(stmt, 0),
          description: try SQLiteResourcePolicy.text(
            stmt, 1, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes),
          createdAt: try SQLiteResourcePolicy.text(
            stmt, 2, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes)))
      status = sqlite3_step(stmt)
    }
    guard status == SQLITE_DONE else { throw failure() }
    return result
  }
  public func undo(expectedRevision: Int64? = nil) throws {
    try moveHistory(from: .history, to: .redo, expectedRevision: expectedRevision)
  }
  public func canRedo() throws -> Bool {
    try scalar("SELECT EXISTS(SELECT 1 FROM redo_history LIMIT 1)") > 0
  }

  public func redo(expectedRevision: Int64? = nil) throws {
    try moveHistory(from: .redo, to: .history, expectedRevision: expectedRevision)
  }

  private func moveHistory(from source: HistoryTable, to destination: HistoryTable,
    expectedRevision: Int64?
  ) throws {
    try execute("BEGIN IMMEDIATE")
    do {
      let stmt = try prepare(
        "SELECT id,document,name,description FROM \(source.rawValue) ORDER BY id DESC LIMIT 1")
      defer { sqlite3_finalize(stmt) }
      let status = sqlite3_step(stmt)
      if status == SQLITE_DONE {
        throw source == .history ? StoreError.noHistory : StoreError.noRedo
      }
      guard status == SQLITE_ROW else { throw failure() }
      let old = try info()
      try requireRevision(expectedRevision, actual: old.revision)
      let id = sqlite3_column_int64(stmt, 0)
      let reference = try SQLiteResourcePolicy.blob(stmt, 1)
      try LedgerCommands.validate(SnapshotBlocks(db: db).read(reference))
      let description = try SQLiteResourcePolicy.text(
        stmt, 3, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes)
      let name = try SQLiteResourcePolicy.text(
        stmt, 2, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes)
      try record(destination, description: description, name: old.name, reference: projectBlob())
      _ = try writeProject(reference, name: name, previousRevision: old.revision)
      try execute("DELETE FROM \(source.rawValue) WHERE id=\(id)")
      if destination == .history { try pruneHistory() }
      try collectUnreferencedSnapshots()
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }
  public func backup(to destination: URL) throws {
    try backup(to: destination, compact: true)
  }

  package func backup(to destination: URL, compact: Bool) throws {
    if Self.refersToSameFile(url, destination) {
      throw StoreError.sqlite("Die Sicherung verweist auf dieselbe Datenbankdatei.")
    }
    try Self.backup(db, to: destination, compact: compact)
  }

  /// Export a consistent snapshot from a private workspace while another
  /// connection may be saving a later revision.
  public static func backupExisting(_ source: URL, to destination: URL) throws {
    guard !refersToSameFile(source, destination) else { throw StoreError.invalidData }
    try SQLiteResourcePolicy.validateFiles(at: source, requireMainFile: true)
    var input: OpaquePointer?
    guard sqlite3_open_v2(source.path, &input, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
      sqlite3_close(input)
      throw StoreError.invalidData
    }
    defer { sqlite3_close(input) }
    try SQLiteResourcePolicy.applyConnectionLimits(input)
    try SQLiteResourcePolicy.validateFiles(at: source, requireMainFile: true)
    sqlite3_busy_timeout(input, 5000)
    try backup(input, to: destination)
  }

  private static func backup(_ input: OpaquePointer?, to destination: URL, compact: Bool = false) throws {
    var output: OpaquePointer?
    guard sqlite3_open(destination.path, &output) == SQLITE_OK else {
      sqlite3_close(output)
      throw StoreError.sqlite("Sicherungsdatei konnte nicht geöffnet werden.")
    }
    defer { sqlite3_close(output) }
    guard let backup = sqlite3_backup_init(output, "main", input, "main") else {
      throw StoreError.sqlite("Sicherung konnte nicht gestartet werden.")
    }
    let status = sqlite3_backup_step(backup, -1)
    let finish = sqlite3_backup_finish(backup)
    guard status == SQLITE_DONE && finish == SQLITE_OK else {
      throw StoreError.sqlite("Sicherung ist fehlgeschlagen.")
    }
    // Backups are standalone files. A WAL-mode header would require sidecars
    // even for the first read-only inspection on some SQLite configurations.
    guard sqlite3_exec(output, "PRAGMA journal_mode=DELETE", nil, nil, nil) == SQLITE_OK else {
      throw StoreError.sqlite(
        "Sicherung konnte nicht als eigenständige Datei abgeschlossen werden.")
    }
    // Keep a valid backup even when optional compaction cannot run.
    if compact { sqlite3_exec(output, "VACUUM", nil, nil, nil) }
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o600], ofItemAtPath: destination.path)
  }
  public static func readBackup(_ source: URL) throws -> (document: PortfolioDocument, name: String)
  {
    try SQLiteResourcePolicy.validateFiles(at: source, requireMainFile: true)
    var input: OpaquePointer?
    guard sqlite3_open_v2(source.path, &input, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      sqlite3_close(input)
      throw StoreError.sqlite("Sicherung konnte nicht gelesen werden.")
    }
    defer { sqlite3_close(input) }
    try SQLiteResourcePolicy.applyConnectionLimits(input)
    try SQLiteResourcePolicy.validateFiles(at: source, requireMainFile: true)
    _ = try PortfolioSchema.readVersion(input)
    var statement: OpaquePointer?
    guard
      sqlite3_prepare_v2(input, "SELECT document,name FROM project WHERE id=1", -1, &statement, nil)
        == SQLITE_OK, let statement
    else { throw StoreError.invalidData }
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW else { throw StoreError.invalidData }
    let data = try SQLiteResourcePolicy.blob(statement, 0)
    let name = try SQLiteResourcePolicy.text(
      statement, 1, maximum: SQLiteResourcePolicy.maximumHistoryTextBytes)
    let document = try SnapshotBlocks(db: input).read(data)
    try LedgerCommands.validate(document)
    return (document, name)
  }

  private func validateMetadata(_ values: String...) throws {
    guard values.allSatisfy({ $0.utf8.count <= SQLiteResourcePolicy.maximumHistoryTextBytes })
    else { throw StoreError.invalidData }
  }
  private func execute(_ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
  }
  private func scalar(_ sql: String) throws -> Int64 {
    let stmt = try prepare(sql)
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { throw failure() }
    return sqlite3_column_int64(stmt, 0)
  }
  private func prepare(_ sql: String) throws -> OpaquePointer {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
      throw failure()
    }
    return stmt
  }
  private func bind(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
    sqlite3_bind_text(stmt, index, value, -1, transient)
  }
  private func bind(_ stmt: OpaquePointer, _ index: Int32, _ value: Data) throws {
    let status = value.withUnsafeBytes {
      sqlite3_bind_blob(stmt, index, $0.baseAddress, Int32(value.count), transient)
    }
    guard status == SQLITE_OK else { throw failure() }
  }
  private func step(_ stmt: OpaquePointer) throws {
    guard sqlite3_step(stmt) == SQLITE_DONE else { throw failure() }
  }
  private func string(_ stmt: OpaquePointer, _ index: Int32) -> String {
    guard let text = sqlite3_column_text(stmt, index) else { return "" }
    return String(cString: text)
  }
  private func failure() -> StoreError {
    StoreError.sqlite(db.map { String(cString: sqlite3_errmsg($0)) } ?? "Datenbank geschlossen")
  }
}
