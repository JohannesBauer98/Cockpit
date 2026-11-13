import CryptoKit
import CSQLite
import Foundation
import PortfolioCore

/// Reads legacy snapshots for migration/backups and dispatches version-5 rows.
struct SnapshotBlocks {
  let db: OpaquePointer?
  private static let magic = Data("VPPS1".utf8)
  private static let maxBlock = 128 * 1024
  static func reference(to json: Data) -> Data { magic + Data(SHA256.hash(data: json)) }

  func read(_ reference: Data) throws -> PortfolioDocument {
    if reference.starts(with: RowStorage.magic) {
      do { return try RowStorage(db: db).read(reference) }
      catch let error as StoreError { throw error }
      catch { throw StoreError.invalidData }
    }
    guard reference.starts(with: Self.magic) else { return try decodePortfolioDocument(reference) }
    guard reference.count == Self.magic.count + SHA256.Digest.byteCount else {
      throw StoreError.invalidData
    }
    let stmt = try prepare("""
      SELECT position,payload FROM snapshot_parts JOIN snapshot_blocks USING(digest)
      WHERE snapshot=? ORDER BY position
      """)
    defer { sqlite3_finalize(stmt) }
    try bind(reference, to: stmt, at: 1)
    var position: Int64 = 0
    var json = Data()
    var status = sqlite3_step(stmt)
    while status == SQLITE_ROW {
      guard sqlite3_column_int64(stmt, 0) == position, let bytes = sqlite3_column_blob(stmt, 1)
      else { throw StoreError.invalidData }
      let count = Int(sqlite3_column_bytes(stmt, 1))
      guard count <= Self.maxBlock + 1 else { throw StoreError.invalidData }
      let blob = Data(bytes: bytes, count: count)
      let block = try unpackSnapshotBlock(blob, limit: Self.maxBlock)
      guard !block.isEmpty, json.count <= maximumDocumentBytes - block.count else {
        throw StoreError.invalidData
      }
      json.append(block)
      position += 1
      status = sqlite3_step(stmt)
    }
    guard status == SQLITE_DONE else { throw failure() }
    guard position > 0, Self.reference(to: json) == reference else { throw StoreError.invalidData }
    return try decodePortfolioDocument(json)
  }

  private func prepare(_ sql: String) throws -> OpaquePointer {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement
    else { throw failure() }
    return statement
  }

  private func bind(_ value: Data, to statement: OpaquePointer, at index: Int32) throws {
    let status = value.withUnsafeBytes {
      sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(value.count),
        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    guard status == SQLITE_OK else { throw failure() }
  }

  private func failure() -> StoreError {
    StoreError.sqlite(db.map { String(cString: sqlite3_errmsg($0)) } ?? "Database is closed")
  }
}
