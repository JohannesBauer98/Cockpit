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
  case invalidData, conflict, noHistory, noRedo, newerVersion
  public var errorDescription: String? {
    switch self {
    case .sqlite(let message): return "Datenbankfehler: \(message)"
    case .invalidData: return "Die Datenbank enthält ungültige Portfoliodaten."
    case .conflict: return "Das Portfolio wurde inzwischen geändert. Bitte neu laden."
    case .noHistory: return "Es ist keine Änderung zum Rückgängigmachen vorhanden."
    case .noRedo: return "Es ist keine Änderung zum Wiederholen vorhanden."
    case .newerVersion:
      return
        "Diese Datenbank wurde mit einer neueren App-Version erstellt. Bitte eine aktuelle Version verwenden."
    }
  }
}

/// The local SQLite database is authoritative. Each revision is committed atomically.
public final class PortfolioStore {
  private static let supportedSchemaVersion: Int64 = 2
  private var db: OpaquePointer?
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  public let url: URL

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
    if openingExisting {
      var file = stat()
      guard url.isFileURL, lstat(url.path, &file) == 0 else {
        throw StoreError.sqlite("Die Vermögen-Datei ist nicht erreichbar.")
      }
      guard (file.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
        throw StoreError.sqlite("Der gewählte Pfad verweist auf keine reguläre Datei.")
      }
      guard access(url.path, R_OK | W_OK) == 0 else {
        throw StoreError.sqlite("Die Vermögen-Datei muss lesbar und beschreibbar sein.")
      }
      guard access(directory.path, W_OK | X_OK) == 0 else {
        throw StoreError.sqlite("Der Ordner der Vermögen-Datei muss beschreibbar sein.")
      }
    } else {
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
      | (openingExisting ? 0 : SQLITE_OPEN_CREATE)
    guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK else {
      let message = failure()
      sqlite3_close(db)
      db = nil
      throw message
    }
    do {
      guard sqlite3_db_readonly(db, "main") == 0 else {
        throw StoreError.sqlite("SQLite kann die Vermögen-Datei nur lesen.")
      }
      sqlite3_busy_timeout(db, 5000)
      let version = try Self.schemaVersion(db)
      if openingExisting {
        guard version > 0 else { throw StoreError.invalidData }
        try validateExistingSchema(version: version)
      }
      try enableWAL()
      try execute("PRAGMA foreign_keys=ON")
      if !openingExisting || version < Self.supportedSchemaVersion {
        try installSchema()
      } else {
        try execute("BEGIN IMMEDIATE; ROLLBACK;")
      }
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

  private func validateExistingSchema(version: Int64) throws {
    let tables = version >= 2 ? "'project','history','redo_history'" : "'project','history'"
    let count = try scalar(
      "SELECT count(*) FROM sqlite_master WHERE type='table' AND name IN (\(tables))")
    guard count == (version >= 2 ? 3 : 2) else { throw StoreError.invalidData }
    try LedgerCommands.validate(snapshot().document)
    let project = try prepare("SELECT updated_at FROM project LIMIT 0")
    sqlite3_finalize(project)
    let history = try prepare("SELECT id,description,created_at,document,name FROM history LIMIT 0")
    sqlite3_finalize(history)
    if version >= 2 {
      let redo = try prepare("SELECT id,description,created_at,document,name FROM redo_history LIMIT 0")
      sqlite3_finalize(redo)
    }
  }

  private func enableWAL() throws {
    let statement = try prepare("PRAGMA journal_mode=WAL")
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW else { throw failure() }
    guard string(statement, 0) == "wal" else {
      throw StoreError.sqlite("SQLite kann im gewählten Ordner keine WAL-Datei führen.")
    }
  }

  private func installSchema() throws {
    try execute(
      """
      BEGIN IMMEDIATE;
      CREATE TABLE IF NOT EXISTS schema_migrations(version INTEGER PRIMARY KEY, applied_at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS project(id INTEGER PRIMARY KEY CHECK(id=1), name TEXT NOT NULL, revision INTEGER NOT NULL, document BLOB NOT NULL, updated_at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS history(id INTEGER PRIMARY KEY, description TEXT NOT NULL, created_at TEXT NOT NULL, document BLOB NOT NULL, name TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS redo_history(id INTEGER PRIMARY KEY, description TEXT NOT NULL, created_at TEXT NOT NULL, document BLOB NOT NULL, name TEXT NOT NULL);
      INSERT OR IGNORE INTO schema_migrations VALUES(1,datetime('now'));
      INSERT OR IGNORE INTO schema_migrations VALUES(2,datetime('now'));
      COMMIT;
      """)
  }

  public func info() throws -> StoreInfo {
    let stmt = try prepare("SELECT name,revision FROM project WHERE id=1")
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { throw StoreError.invalidData }
    return StoreInfo(name: string(stmt, 0), revision: sqlite3_column_int64(stmt, 1))
  }
  public func read() throws -> PortfolioDocument {
    let stmt = try prepare("SELECT document FROM project WHERE id=1")
    defer { sqlite3_finalize(stmt) }
    let result = sqlite3_step(stmt)
    guard result == SQLITE_ROW else {
      if result != SQLITE_DONE { throw failure() }
      throw StoreError.invalidData
    }
    return try decodePortfolioDocument(data(stmt, 0))
  }
  /// One SQL statement keeps the document and its optimistic-lock revision together.
  public func snapshot() throws -> (document: PortfolioDocument, info: StoreInfo) {
    let stmt = try prepare("SELECT document,name,revision FROM project WHERE id=1")
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { throw StoreError.invalidData }
    return (
      try decodePortfolioDocument(data(stmt, 0)),
      StoreInfo(name: string(stmt, 1), revision: sqlite3_column_int64(stmt, 2))
    )
  }
  @discardableResult public func save(
    _ document: PortfolioDocument, name: String, description: String = "Änderung",
    recordHistory: Bool = true, expectedRevision: Int64? = nil
  ) throws -> Int64 {
    try LedgerCommands.validate(document)
    try execute("BEGIN IMMEDIATE")
    do {
      let revision = try write(
        document, name: name, description: description, recordHistory: recordHistory,
        expectedRevision: expectedRevision)
      try execute("DELETE FROM redo_history")
      try execute("COMMIT")
      return revision
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }
  private func write(
    _ document: PortfolioDocument, name: String, description: String, recordHistory: Bool,
    expectedRevision: Int64?
  ) throws -> Int64 {
    let exists = try scalar("SELECT count(*) FROM project") != 0
    let old = exists ? try info() : StoreInfo(name: name, revision: 0)
    if let expectedRevision, expectedRevision != old.revision { throw StoreError.conflict }
    if exists && recordHistory {
      let stmt = try prepare(
        "INSERT INTO history(description,created_at,document,name) SELECT ?,?,document,name FROM project WHERE id=1"
      )
      defer { sqlite3_finalize(stmt) }
      bind(stmt, 1, description)
      bind(stmt, 2, ISO8601DateFormatter().string(from: Date()))
      try step(stmt)
    }
    let stmt = try prepare("INSERT OR REPLACE INTO project VALUES(1,?,?,?,?)")
    defer { sqlite3_finalize(stmt) }
    bind(stmt, 1, name)
    sqlite3_bind_int64(stmt, 2, old.revision + 1)
    let encoded = try encodePortfolioDocument(document)
    _ = encoded.withUnsafeBytes {
      sqlite3_bind_blob(stmt, 3, $0.baseAddress, Int32(encoded.count), transient)
    }
    bind(stmt, 4, ISO8601DateFormatter().string(from: Date()))
    try step(stmt)
    try execute(
      "DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY id DESC LIMIT 30)")
    return old.revision + 1
  }
  public func history() throws -> [HistoryEntry] {
    let stmt = try prepare("SELECT id,description,created_at FROM history ORDER BY id DESC")
    defer { sqlite3_finalize(stmt) }
    var result: [HistoryEntry] = []
    var status = sqlite3_step(stmt)
    while status == SQLITE_ROW {
      result.append(
        HistoryEntry(
          id: sqlite3_column_int64(stmt, 0), description: string(stmt, 1),
          createdAt: string(stmt, 2)))
      status = sqlite3_step(stmt)
    }
    guard status == SQLITE_DONE else { throw failure() }
    return result
  }
  public func undo(expectedRevision: Int64? = nil) throws {
    try execute("BEGIN IMMEDIATE")
    do {
      let stmt = try prepare(
        "SELECT id,document,name,description FROM history ORDER BY id DESC LIMIT 1")
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_step(stmt) == SQLITE_ROW else { throw StoreError.noHistory }
      let id = sqlite3_column_int64(stmt, 0)
      let document = try decodePortfolioDocument(data(stmt, 1))
      let name = string(stmt, 2)
      let redo = try prepare(
        "INSERT INTO redo_history(description,created_at,document,name) SELECT ?,?,document,name FROM project WHERE id=1"
      )
      defer { sqlite3_finalize(redo) }
      bind(redo, 1, string(stmt, 3))
      bind(redo, 2, ISO8601DateFormatter().string(from: Date()))
      try step(redo)
      _ = try write(
        document, name: name, description: "Rückgängig", recordHistory: false,
        expectedRevision: expectedRevision
      )
      try execute("DELETE FROM history WHERE id=\(id)")
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }
  public func canRedo() throws -> Bool { try scalar("SELECT count(*) FROM redo_history") > 0 }

  public func redo(expectedRevision: Int64? = nil) throws {
    try execute("BEGIN IMMEDIATE")
    do {
      let stmt = try prepare(
        "SELECT id,document,name,description FROM redo_history ORDER BY id DESC LIMIT 1")
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_step(stmt) == SQLITE_ROW else { throw StoreError.noRedo }
      let id = sqlite3_column_int64(stmt, 0)
      let document = try decodePortfolioDocument(data(stmt, 1))
      _ = try write(
        document, name: string(stmt, 2), description: string(stmt, 3), recordHistory: true,
        expectedRevision: expectedRevision)
      try execute("DELETE FROM redo_history WHERE id=\(id)")
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }
  public func backup(to destination: URL) throws {
    if Self.refersToSameFile(url, destination) {
      throw StoreError.sqlite("Die Sicherung verweist auf dieselbe Datenbankdatei.")
    }
    var output: OpaquePointer?
    guard sqlite3_open(destination.path, &output) == SQLITE_OK else {
      sqlite3_close(output)
      throw StoreError.sqlite("Sicherungsdatei konnte nicht geöffnet werden.")
    }
    defer { sqlite3_close(output) }
    guard let backup = sqlite3_backup_init(output, "main", db, "main") else {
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
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o600], ofItemAtPath: destination.path)
  }
  public static func readBackup(_ source: URL) throws -> (document: PortfolioDocument, name: String)
  {
    var input: OpaquePointer?
    guard sqlite3_open_v2(source.path, &input, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      sqlite3_close(input)
      throw StoreError.sqlite("Sicherung konnte nicht gelesen werden.")
    }
    defer { sqlite3_close(input) }
    _ = try schemaVersion(input)
    var statement: OpaquePointer?
    guard
      sqlite3_prepare_v2(input, "SELECT document,name FROM project WHERE id=1", -1, &statement, nil)
        == SQLITE_OK
    else { throw StoreError.invalidData }
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0),
      let name = sqlite3_column_text(statement, 1)
    else { throw StoreError.invalidData }
    let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
    let document = try decodePortfolioDocument(data)
    try LedgerCommands.validate(document)
    return (document, String(cString: name))
  }
  private static func schemaVersion(_ connection: OpaquePointer?) throws -> Int64 {
    var statement: OpaquePointer?
    guard
      sqlite3_prepare_v2(
        connection,
        "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='schema_migrations'",
        -1, &statement, nil) == SQLITE_OK
    else { throw StoreError.invalidData }
    guard sqlite3_step(statement) == SQLITE_ROW else {
      sqlite3_finalize(statement)
      throw StoreError.invalidData
    }
    let exists = sqlite3_column_int64(statement, 0) > 0
    sqlite3_finalize(statement)
    guard exists else { return 0 }
    statement = nil
    guard
      sqlite3_prepare_v2(
        connection, "SELECT max(version) FROM schema_migrations", -1,
        &statement, nil) == SQLITE_OK
    else { throw StoreError.invalidData }
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW else { throw StoreError.invalidData }
    let version = sqlite3_column_int64(statement, 0)
    guard version <= supportedSchemaVersion else { throw StoreError.newerVersion }
    return version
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
  private func step(_ stmt: OpaquePointer) throws {
    guard sqlite3_step(stmt) == SQLITE_DONE else { throw failure() }
  }
  private func string(_ stmt: OpaquePointer, _ index: Int32) -> String {
    guard let text = sqlite3_column_text(stmt, index) else { return "" }
    return String(cString: text)
  }
  private func data(_ stmt: OpaquePointer, _ index: Int32) -> Data {
    let count = Int(sqlite3_column_bytes(stmt, index))
    guard count > 0, let bytes = sqlite3_column_blob(stmt, index) else { return Data() }
    return Data(bytes: bytes, count: count)
  }
  private func failure() -> StoreError {
    StoreError.sqlite(db.map { String(cString: sqlite3_errmsg($0)) } ?? "Datenbank geschlossen")
  }
}
