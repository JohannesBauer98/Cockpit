import CryptoKit
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

func checkRowStorage(in directory: URL) throws -> Int {
  let url = directory.appendingPathComponent("rows.sqlite")
  let store = try PortfolioStore.createNew(url)
  let prices: [Price] = (0..<4_000).map { (index: Int) -> Price in
    let year = 2000 + index / 336
    let month = index / 28 % 12 + 1
    let day = index % 28 + 1
    return Price(date: String(format: "%04d-%02d-%02d", year, month, day), value: "\(index + 1).12345678")
  }
  var document = PortfolioDocument(securities: (0..<6).map {
    Security(id: "security-\($0)", name: "Security \($0)", currency: "EUR", prices: prices,
      latest: Price(date: "2026-11-12", value: "123.12345678"))
  })
  document.rawXml = "<client><!-- preserved source metadata --></client>"
  document.exchangeRates = [
    ExchangeRate(date: "2026-11-12", baseCurrency: "EUR", currency: "USD", rate: "1.123456789012345678")
  ]
  try store.save(document, name: "Rows", recordHistory: false)
  func fileBytes(_ url: URL) throws -> Int {
    (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
  }
  let sizeBefore = try fileBytes(url)
  let quoteRows = try storedBlob(url, sql: "SELECT CAST(count(*) AS BLOB) FROM quote_values")
  let xmlRows = try storedBlob(url, sql: "SELECT CAST(count(*) AS BLOB) FROM document_fields WHERE field='rawXml'")
  let original = document
  for index in document.securities.indices {
    document.securities[index].latest?.value = "124.12345678"
    document.securities[index].latestDetails = LatestQuoteDetails(volume: "123456789012345678")
  }
  try store.save(document, name: "Rows")
  let sizeAfter = try fileBytes(url)
  try require(sizeAfter - sizeBefore <= 45_056,
    "Six latest quotes grow the file by at most 44 KiB, independent of historical series length")
  try require(try storedBlob(url, sql: "SELECT CAST(count(*) AS BLOB) FROM quote_values") == quoteRows
    && storedBlob(url, sql: "SELECT CAST(count(*) AS BLOB) FROM document_fields WHERE field='rawXml'") == xmlRows,
    "Live updates copy neither historical prices, FX values nor source XML")
  try require(try store.read() == document, "Typed quote rows preserve exact decimal strings")
  try store.undo()
  try require(try store.read() == original, "Undo changes latest quotes without rewriting the series")
  let noopRevision = try store.info().revision
  let noopSize = try Data(contentsOf: url)
  try store.save(original, name: "Rows")
  try require(try store.info().revision == noopRevision && store.canRedo() && Data(contentsOf: url) == noopSize,
    "Identical saves preserve revision, redo, and database bytes")
  try store.redo()
  let updated = document
  // Returning to an existing state discards the physical tip. The next save
  // must compare against the retained state, not stale open row intervals.
  try store.save(original, name: "Rows", recordHistory: false)
  document = original
  document.securities[0].name = "Renamed after existing state"
  try store.save(document, name: "Rows")
  try require(try store.read() == document, "Saving after reusing an existing state rebases version intervals")
  try store.undo()
  try require(try store.read() == original, "Existing states remain undoable after branching")
  try store.redo()
  // Preserve imported order, duplicate dates and optional nil versus empty.
  document.securities[0].prices = [prices[2], prices[0], prices[0]]
  let duplicateRate = document.exchangeRates![0]
  document.exchangeRates?.append(duplicateRate)
  try store.save(document, name: "Rows")
  try require(try store.read() == document, "Legacy duplicate observations and array ordering are not silently normalized")
  document.securities.remove(at: 2)
  document.securities.reverse()
  document.exchangeRates = []
  try store.save(document, name: "Rows")
  try require(try store.read() == document, "Removing and reordering securities retains their correct series")
  document.exchangeRates = nil
  try store.save(document, name: "Rows")
  try require(try store.read().exchangeRates == nil, "An absent FX list remains distinct from an empty list")
  for index in 0..<35 {
    document.securities[0].latest = Price(date: "2026-11-12", value: "\(index).00000001")
    try store.save(document, name: "Rows")
  }
  try require(try store.history().count == 30 && store.read() == document,
    "Pruning retains the last thirty undo states")
  try require(try storedBlob(url, sql: """
    SELECT CAST(count(*) AS BLOB) FROM quote_values
    WHERE NOT EXISTS (SELECT 1 FROM row_states WHERE id>=since AND (until IS NULL OR id<until))
    """) == Data("0".utf8), "Pruning deletes obsolete quote versions")
  let bytes = try Data(contentsOf: url)
  _ = try PortfolioStore.openExisting(url).read()
  try require(try Data(contentsOf: url) == bytes, "Opening a current database alone does not grow or rewrite it")
  let backup = directory.appendingPathComponent("rows-backup.sqlite")
  try store.backup(to: backup)
  try require(try PortfolioStore.readBackup(backup).document == document,
    "Read-only row backups reconstruct all document fields")
  // Migration is independently assembled from the documented v4 block format.
  let migration = directory.appendingPathComponent("v4.sqlite")
  _ = try PortfolioStore.createNew(migration)
  try codecSQL(migration, """
    DROP TABLE quote_values; DROP TABLE quote_series; DROP TABLE quote_days; DROP TABLE document_fields; DROP TABLE row_states;
    DELETE FROM schema_migrations WHERE version>4;
    CREATE TABLE snapshot_blocks(digest BLOB PRIMARY KEY,payload BLOB NOT NULL) WITHOUT ROWID;
    CREATE TABLE snapshot_parts(snapshot BLOB NOT NULL,position INTEGER NOT NULL,
      digest BLOB NOT NULL REFERENCES snapshot_blocks(digest),PRIMARY KEY(snapshot,position)) WITHOUT ROWID;
    CREATE INDEX snapshot_parts_digest ON snapshot_parts(digest);
    """)
  func legacyReference(_ value: PortfolioDocument) throws -> Data {
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(value)
    let reference = Data("VPPS1".utf8) + Data(SHA256.hash(data: data))
    for (position, start) in stride(from: 0, to: data.count, by: 65_536).enumerated() {
      let part = data.subdata(in: start..<min(start + 65_536, data.count))
      let digest = Data(SHA256.hash(data: part))
      try codecSQL(migration, """
        INSERT OR IGNORE INTO snapshot_blocks VALUES(\(sqlBlob(digest)),\(sqlBlob(Data([0]) + part)));
        INSERT INTO snapshot_parts VALUES(\(sqlBlob(reference)),\(position),\(sqlBlob(digest)));
        """)
    }
    return reference
  }
  let before = try legacyReference(original), current = try legacyReference(updated)
  let future = try legacyReference(document)
  try codecSQL(migration, """
    UPDATE project SET document=\(sqlBlob(current)),revision=42,name='Current';
    INSERT INTO history VALUES(1,'Before update','2026-11-12T10:00:00Z',\(sqlBlob(before)),'Before');
    INSERT INTO redo_history VALUES(1,'Future update','2026-11-12T11:00:00Z',\(sqlBlob(future)),'Future');
    """)
  let damaged = directory.appendingPathComponent("damaged-v4.sqlite")
  try FileManager.default.copyItem(at: migration, to: damaged)
  try codecSQL(damaged, "UPDATE redo_history SET document=X'565050533100';")
  let damagedBytes = try Data(contentsOf: damaged)
  var rejected = false
  do { _ = try PortfolioStore.openExisting(damaged) } catch { rejected = true }
  try require(try rejected && Data(contentsOf: damaged) == damagedBytes,
    "A corrupt v4 history rolls back every row and schema change")
  let noRedo = directory.appendingPathComponent("v4-no-redo.sqlite")
  try FileManager.default.copyItem(at: migration, to: noRedo)
  try codecSQL(noRedo, "DELETE FROM redo_history;")
  let noRedoStore = try PortfolioStore.openExisting(noRedo)
  let countBefore = try storedBlob(noRedo, sql: "SELECT CAST(count(*) AS BLOB) FROM quote_values")
  var live = updated
  live.securities[0].latest?.value = "999.00000001"
  try noRedoStore.save(live, name: "Current")
  try require(try noRedoStore.read() == live
    && storedBlob(noRedo, sql: "SELECT CAST(count(*) AS BLOB) FROM quote_values") == countBefore,
    "The first post-migration live update does not duplicate any historical observation")
  let migrated = try PortfolioStore.openExisting(migration)
  try require(try migrated.read() == updated && migrated.info().revision == 42
    && migrated.history()[0].createdAt == "2026-11-12T10:00:00Z", "V4 migration preserves the current revision and history metadata")
  try migrated.undo()
  try require(try migrated.read() == original && migrated.info().name == "Before", "V4 undo survives migration")
  try migrated.redo(); try migrated.redo()
  try require(try migrated.read() == document && migrated.info().name == "Future", "V4 redo survives migration")
  try require(try storedBlob(migration, sql: "SELECT CAST(count(*) AS BLOB) FROM sqlite_master WHERE name IN ('snapshot_blocks','snapshot_parts')") == Data("0".utf8),
    "Successful migration removes all obsolete full snapshot blocks")
  print("Row storage growth: \(sizeAfter - sizeBefore) bytes for six live quotes and 24,000 historical prices")
  return 20
}
