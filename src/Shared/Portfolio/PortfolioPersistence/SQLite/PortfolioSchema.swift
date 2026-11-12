import CSQLite

enum PortfolioSchema {
  static let currentVersion: Int64 = 4

  static let legacyTablesSQL = """
    CREATE TABLE IF NOT EXISTS schema_migrations(version INTEGER PRIMARY KEY, applied_at TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS project(id INTEGER PRIMARY KEY CHECK(id=1), name TEXT NOT NULL, revision INTEGER NOT NULL, document BLOB NOT NULL, updated_at TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS history(id INTEGER PRIMARY KEY, description TEXT NOT NULL, created_at TEXT NOT NULL, document BLOB NOT NULL, name TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS redo_history(id INTEGER PRIMARY KEY, description TEXT NOT NULL, created_at TEXT NOT NULL, document BLOB NOT NULL, name TEXT NOT NULL);
    """

  static let snapshotTablesSQL = """
    CREATE TABLE snapshot_blocks(
      digest BLOB PRIMARY KEY, payload BLOB NOT NULL
    ) WITHOUT ROWID;
    CREATE TABLE snapshot_parts(
      snapshot BLOB NOT NULL, position INTEGER NOT NULL,
      digest BLOB NOT NULL REFERENCES snapshot_blocks(digest),
      PRIMARY KEY(snapshot,position)
    ) WITHOUT ROWID;
    CREATE INDEX snapshot_parts_digest ON snapshot_parts(digest);
    """

  static func readVersion(_ connection: OpaquePointer?) throws -> Int64 {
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
    guard version <= currentVersion else { throw StoreError.newerVersion }
    return version
  }
}
