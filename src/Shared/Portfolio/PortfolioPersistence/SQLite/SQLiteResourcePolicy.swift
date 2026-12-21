import CSQLite
import Darwin
import Foundation

/// Bounds work performed while opening SQLite files supplied outside the process.
enum SQLiteResourcePolicy {
  static let maximumHistoryEntries = 30
  static let maximumHistoryTextBytes = 16 * 1024
  static let maximumHistoryMetadataBytes = 2 * 1024 * 1024
  static let maximumStorageTextBytes = 16 * 1024
  static let maximumStorageRows = 1_000_000

  // One current snapshot plus thirty undo/redo states can legitimately retain
  // up to thirty-one logical documents. Leave room for SQLite row/index
  // overhead and free pages while still rejecting effectively unbounded files.
  private static let maximumDatabaseBytes = Int64(maximumDocumentBytes) * 48
  static let maximumSnapshotBytes = maximumDocumentBytes + 13
  static let maximumSQLiteValueBytes = maximumDocumentBytes + 2 * 1024 * 1024
  private static let maximumMaterializedBytes = maximumDocumentBytes + 128 * 1024 * 1024
  private static let estimatedObjectBytes = 128

  static func validateFiles(at url: URL, requireMainFile: Bool) throws {
    var total: Int64 = 0
    let paths = [url.path, url.path + "-wal", url.path + "-shm", url.path + "-journal"]
    for (index, path) in paths.enumerated() {
      var file = stat()
      guard lstat(path, &file) == 0 else {
        if (index == 0 && requireMainFile) || errno != ENOENT {
          throw StoreError.invalidData
        }
        continue
      }
      guard (file.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), file.st_size >= 0,
        file.st_size <= maximumDatabaseBytes - total
      else { throw StoreError.invalidData }
      total += file.st_size
    }
  }

  static func applyConnectionLimits(_ db: OpaquePointer?) throws {
    guard let db else { throw StoreError.invalidData }
    _ = sqlite3_limit(db, SQLITE_LIMIT_LENGTH, Int32(maximumSQLiteValueBytes))
    _ = sqlite3_limit(db, SQLITE_LIMIT_SQL_LENGTH, 64 * 1024)
    _ = sqlite3_limit(db, SQLITE_LIMIT_COLUMN, 64)
    _ = sqlite3_limit(db, SQLITE_LIMIT_COMPOUND_SELECT, 8)
    _ = sqlite3_limit(db, SQLITE_LIMIT_VARIABLE_NUMBER, 64)
    _ = sqlite3_limit(db, SQLITE_LIMIT_EXPR_DEPTH, 100)
  }

  static func textByteCount(
    _ statement: OpaquePointer, _ column: Int32, maximum: Int = maximumStorageTextBytes
  ) throws -> Int {
    guard sqlite3_column_type(statement, column) == SQLITE_TEXT else {
      throw StoreError.invalidData
    }
    let count = Int(sqlite3_column_bytes(statement, column))
    guard count <= maximum else { throw StoreError.invalidData }
    return count
  }

  static func blobByteCount(
    _ statement: OpaquePointer, _ column: Int32, maximum: Int = maximumSnapshotBytes
  ) throws -> Int {
    guard sqlite3_column_type(statement, column) == SQLITE_BLOB else {
      throw StoreError.invalidData
    }
    let count = Int(sqlite3_column_bytes(statement, column))
    guard count <= maximum else { throw StoreError.invalidData }
    return count
  }

  static func text(
    _ statement: OpaquePointer, _ column: Int32, maximum: Int = maximumStorageTextBytes
  ) throws -> String {
    let count = try textByteCount(statement, column, maximum: maximum)
    guard count > 0 else { return "" }
    guard let bytes = sqlite3_column_text(statement, column),
      let value = String(
        bytes: UnsafeBufferPointer(start: bytes, count: count), encoding: .utf8)
    else { throw StoreError.invalidData }
    return value
  }

  static func blob(
    _ statement: OpaquePointer, _ column: Int32, maximum: Int = maximumSnapshotBytes
  ) throws -> Data {
    let count = try blobByteCount(statement, column, maximum: maximum)
    guard count > 0 else { return Data() }
    guard let bytes = sqlite3_column_blob(statement, column) else { throw StoreError.invalidData }
    return Data(bytes: bytes, count: count)
  }

  struct ReadBudget {
    private(set) var remainingBytes = SQLiteResourcePolicy.maximumMaterializedBytes
    private var rows = 0

    init() {}

    mutating func consume(rowBytes: Int) throws {
      let (charge, overflow) = rowBytes.addingReportingOverflow(
        SQLiteResourcePolicy.estimatedObjectBytes)
      guard !overflow, rowBytes >= 0,
        rows < SQLiteResourcePolicy.maximumStorageRows, charge <= remainingBytes
      else { throw StoreError.invalidData }
      rows += 1
      remainingBytes -= charge
    }
  }
}
