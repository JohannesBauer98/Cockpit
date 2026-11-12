import CryptoKit
import CSQLite
import Foundation
import PortfolioCore

/// A revision is an ordered list of immutable blocks. Current, undo and redo
/// can point at the same block regardless of which document fields changed.
struct SnapshotBlocks {
  let db: OpaquePointer?
  private static let magic = Data("VPPS1".utf8)
  private static let minBlock = 8 * 1024
  private static let maxBlock = 128 * 1024
  private static let gear: [UInt64] = (0..<256).map { index in
    var value = UInt64(index) &+ 0x9e3779b97f4a7c15
    value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
    value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
    return value ^ (value >> 31)
  }

  static func reference(to json: Data) -> Data { magic + Data(SHA256.hash(data: json)) }

  func read(_ reference: Data) throws -> PortfolioDocument {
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

  /// Called inside the same transaction as the change to the revision tables.
  func store(_ json: Data, reference: Data) throws {
    let existing = try prepare("SELECT 1 FROM snapshot_parts WHERE snapshot=? LIMIT 1")
    defer { sqlite3_finalize(existing) }
    try bind(reference, to: existing, at: 1)
    let found = sqlite3_step(existing)
    if found == SQLITE_ROW { return }
    guard found == SQLITE_DONE else { throw failure() }

    let find = try prepare("SELECT 1 FROM snapshot_blocks WHERE digest=?")
    defer { sqlite3_finalize(find) }
    let insert = try prepare("INSERT INTO snapshot_blocks VALUES(?,?)")
    defer { sqlite3_finalize(insert) }
    let part = try prepare("INSERT INTO snapshot_parts VALUES(?,?,?)")
    defer { sqlite3_finalize(part) }
    for (position, range) in Self.ranges(in: json).enumerated() {
      let block = json.subdata(in: range)
      let digest = Data(SHA256.hash(data: block))
      try bind(digest, to: find, at: 1)
      let status = sqlite3_step(find)
      guard sqlite3_reset(find) == SQLITE_OK else { throw failure() }
      if status == SQLITE_DONE {
        try bind(digest, to: insert, at: 1)
        try bind(packSnapshotBlock(block), to: insert, at: 2)
        try stepAndReset(insert)
      } else if status != SQLITE_ROW {
        throw failure()
      }
      try bind(reference, to: part, at: 1)
      sqlite3_bind_int64(part, 2, Int64(position))
      try bind(digest, to: part, at: 3)
      try stepAndReset(part)
    }
  }

  /// Keep top-level fields separate, then split large fields on their content.
  /// A metadata edit cannot duplicate a block from an unrelated large field.
  private static func ranges(in json: Data) -> [Range<Int>] {
    json.withUnsafeBytes { buffer in
      let bytes = buffer.bindMemory(to: UInt8.self)
      let gear = Self.gear
      var ranges: [Range<Int>] = []
      var start = 0
      var hash: UInt64 = 0
      var depth = 0
      var inString = false
      var escaped = false
      for index in bytes.indices {
        let byte = bytes[index]
        var fieldEnd = false
        if inString {
          if escaped { escaped = false }
          else if byte == 0x5c { escaped = true }
          else if byte == 0x22 { inString = false }
        } else {
          switch byte {
          case 0x22: inString = true
          case 0x7b, 0x5b: depth += 1
          case 0x7d, 0x5d: depth -= 1
          case 0x2c: fieldEnd = depth == 1
          default: break
          }
        }
        hash = (hash << 1) &+ gear[Int(byte)]
        let size = index - start + 1
        if fieldEnd || (size >= minBlock && (hash & 0x7fff == 0 || size == maxBlock)) {
          ranges.append(start..<(index + 1))
          start = index + 1
          hash = 0
        }
      }
      if start < bytes.count { ranges.append(start..<bytes.count) }
      return ranges
    }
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

  private func stepAndReset(_ statement: OpaquePointer) throws {
    guard sqlite3_step(statement) == SQLITE_DONE, sqlite3_reset(statement) == SQLITE_OK
    else { throw failure() }
  }

  private func failure() -> StoreError {
    StoreError.sqlite(db.map { String(cString: sqlite3_errmsg($0)) } ?? "Database is closed")
  }
}
