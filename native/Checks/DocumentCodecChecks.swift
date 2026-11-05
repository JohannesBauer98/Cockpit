import CSQLite
import Foundation
import PortfolioCore
import PortfolioPersistence

/// Exercises the persisted on-disk contract, including pre-compression databases.
func runDocumentCodecChecks() throws -> Int {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "vermoegen-codec-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: directory) }
  let url = directory.appendingPathComponent("compressed.sqlite")
  let store = try PortfolioStore(url: url)
  var legacy = PortfolioDocument()
  legacy.properties = ["note": String(repeating: "Vermögen – historische Kurse\n", count: 10_000)]
  try replaceStoredBlob(url, with: JSONEncoder().encode(legacy))
  try require(try store.read() == legacy, "Frühere unkomprimierte JSON-Datenbanken bleiben lesbar")
  var updated = legacy
  updated.properties?["second"] = "Neue Revision"
  try store.save(updated, name: "Komprimiert")
  let blob = try storedBlob(url)
  try require(
    blob.starts(with: Data("VPPZ1".utf8)) && blob.count < 10_000
      && (try store.read()) == updated,
    "Große SQLite-Snapshots werden verlustfrei und wirksam mit LZFSE komprimiert")
  try store.undo()
  try require(try store.read() == legacy, "Rückgängig liest alte unkomprimierte Historieneinträge")
  try store.redo()
  try require(try store.read() == updated, "Wiederholen erhält komprimierte Historieneinträge")
  let backup = directory.appendingPathComponent("backup.sqlite")
  try store.backup(to: backup)
  try require(
    try PortfolioStore.readBackup(backup).document == updated,
    "Komprimierte Online-Sicherungen sind verlustfrei lesbar")
  var incorrectLength = blob
  // The declared length is one byte short; the decoder must detect truncation.
  let length = blob[5..<13].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) } - 1
  for (index, shift) in stride(from: 56, through: 0, by: -8).enumerated() {
    incorrectLength[5 + index] = UInt8((length >> shift) & 0xff)
  }
  var excessiveLength = blob
  excessiveLength.replaceSubrange(5..<13, with: [UInt8](repeating: 255, count: 8))
  for damaged in [incorrectLength, excessiveLength, Data(blob.prefix(15))] {
    try replaceStoredBlob(url, with: damaged)
    var rejected = false
    do { _ = try store.read() } catch StoreError.invalidData { rejected = true }
    try require(rejected, "Beschädigte oder übergroße komprimierte Snapshots werden abgewiesen")
  }
  return 8
}

private func storedBlob(_ url: URL) throws -> Data {
  var db: OpaquePointer?
  guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
    sqlite3_close(db)
    throw StoreError.invalidData
  }
  defer { sqlite3_close(db) }
  var statement: OpaquePointer?
  guard
    sqlite3_prepare_v2(db, "SELECT document FROM project WHERE id=1", -1, &statement, nil)
      == SQLITE_OK
  else { throw CheckFailure(description: "Codec SELECT: \(String(cString: sqlite3_errmsg(db)))") }
  defer { sqlite3_finalize(statement) }
  guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0)
  else { throw CheckFailure(description: "Codec ROW: \(String(cString: sqlite3_errmsg(db)))") }
  return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
}

private func replaceStoredBlob(_ url: URL, with data: Data) throws {
  var db: OpaquePointer?
  guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
    sqlite3_close(db)
    throw StoreError.invalidData
  }
  defer { sqlite3_close(db) }
  var statement: OpaquePointer?
  guard
    sqlite3_prepare_v2(db, "UPDATE project SET document=? WHERE id=1", -1, &statement, nil)
      == SQLITE_OK
  else { throw StoreError.invalidData }
  defer { sqlite3_finalize(statement) }
  let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  _ = data.withUnsafeBytes {
    sqlite3_bind_blob(statement, 1, $0.baseAddress, Int32(data.count), transient)
  }
  guard sqlite3_step(statement) == SQLITE_DONE else { throw StoreError.invalidData }
}
