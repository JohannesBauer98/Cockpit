import CSQLite
import Foundation
import PortfolioCore
import PortfolioPersistence

/// Exercises the persisted on-disk contract, including pre-compression databases.
func runDocumentCodecChecks() throws -> Int {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "cockpit-codec-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: directory) }
  let url = directory.appendingPathComponent("compressed.sqlite")
  _ = try PortfolioStore.createNew(url)
  var legacy = PortfolioDocument()
  legacy.properties = ["note": String(repeating: "Vermögen – historische Kurse\n", count: 10_000)]
  var updated = legacy
  updated.properties?["second"] = "Neue Revision"
  // A mixed v3 stack: the previous state is a full snapshot; redo is a
  // compact record based on the current state (which is still legacy JSON).
  var withRate = legacy
  let rate = ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: "1.02")
  withRate.exchangeRates = [rate]
  let redo = Data("""
    VPPD1{"securityChanges":[],"transactions":{"sourceCount":0,"removed":[],"added":[]},"exchangeRates":{"sourceCount":0,"removed":[],"added":[{"index":0,"value":{"date":"2025-01-02","baseCurrency":"EUR","currency":"USD","rate":"1.02"}}]},"hasExchangeRates":true}
    """.utf8)
  try codecSQL(url, """
    DROP TABLE quote_values; DROP TABLE quote_series; DROP TABLE quote_days; DROP TABLE document_fields; DROP TABLE row_states;
    DELETE FROM schema_migrations WHERE version>3;
    UPDATE project SET document=\(try sqlBlob(JSONEncoder().encode(legacy))), revision=7;
    INSERT INTO history(description,created_at,document,name)
      VALUES('Old snapshot','2025-01-01',\(try sqlBlob(JSONEncoder().encode(PortfolioDocument()))),'Before');
    INSERT INTO redo_history(description,created_at,document,name)
      VALUES('Old difference','2025-01-02',\(sqlBlob(redo)),'Future');
    """)
  let damagedURL = directory.appendingPathComponent("damaged-legacy.sqlite")
  try FileManager.default.copyItem(at: url, to: damagedURL)
  try codecSQL(damagedURL, "UPDATE redo_history SET document=X'5650504431';")
  var migrationRejected = false
  do { _ = try PortfolioStore.openExisting(damagedURL) }
  catch StoreError.invalidData { migrationRejected = true }
  try require(try migrationRejected
    && storedBlob(damagedURL, sql: "SELECT CAST(max(version) AS BLOB) FROM schema_migrations") == Data("3".utf8)
    && PortfolioStore.readBackup(damagedURL).document == legacy,
    "A damaged legacy record rolls back the entire migration and leaves the current state readable")
  try require(try PortfolioStore.readBackup(url).document == legacy, "Legacy backup is readable without a migration")
  let store = try PortfolioStore.openExisting(url)
  try require(try store.read() == legacy && store.info().revision == 7,
    "Migration preserves the current state and revision")
  try store.undo()
  try require(try store.read() == PortfolioDocument(), "Migration preserves a legacy full undo record")
  try store.redo()
  try store.redo()
  try require(try store.read() == withRate, "Migration reconstructs a legacy compact redo record")
  try store.undo()
  try store.save(updated, name: "Komprimiert")
  let blob = try storedBlob(url, sql: """
    SELECT payload FROM document_fields WHERE substr(payload,1,5)=X'5650505A31' ORDER BY length(payload) DESC LIMIT 1
    """)
  try require(
    try storedBlob(url).starts(with: Data("VPPR1".utf8)) && blob.count < 10_000
      && store.read() == updated, "Large metadata fields are shared losslessly compressed rows")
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
    try codecSQL(url, """
      UPDATE document_fields SET payload=\(sqlBlob(damaged)) WHERE field='properties' AND until IS NULL;
      """)
    var rejected = false
    do { _ = try store.read() } catch StoreError.invalidData { rejected = true }
    try require(rejected, "Beschädigte oder übergroße komprimierte Snapshots werden abgewiesen")
  }
  return 12 + (try checkCompactHistory(in: directory)) + (try checkRowStorage(in: directory))
    + (try checkRowStorageTransitions(in: directory)) + (try checkRowStorageIdentity(in: directory))
    + (try checkOpeningResourcePolicy(in: directory))
}

private func checkOpeningResourcePolicy(in directory: URL) throws -> Int {
  let source = directory.appendingPathComponent("resource-policy.sqlite")
  let store = try PortfolioStore.createNew(source)
  let document = PortfolioDocument(securities: [
    Security(id: "bounded", name: "Bounded", currency: "EUR", prices: [
      Price(date: "2026-01-02", value: "12.34")
    ])
  ])
  try store.save(document, name: "Resource policy", recordHistory: false)
  let ordinary = try PortfolioStore.openExisting(source)
  try require(try ordinary.read() == document && ordinary.history().isEmpty,
    "Ordinary portfolios remain readable under the opening resource policy")

  let excessiveHistory = directory.appendingPathComponent("excessive-history.sqlite")
  try store.backup(to: excessiveHistory)
  try codecSQL(excessiveHistory, """
    WITH RECURSIVE entries(value) AS (
      VALUES(1) UNION ALL SELECT value+1 FROM entries WHERE value<31
    )
    INSERT INTO history(description,created_at,document,name)
      SELECT 'Entry ' || value,'2026-01-02T00:00:00Z',project.document,'Resource policy'
      FROM entries CROSS JOIN project;
    """)
  let excessiveHistoryBytes = try Data(contentsOf: excessiveHistory)
  var rejected = false
  do { _ = try PortfolioStore.openExisting(excessiveHistory) }
  catch StoreError.invalidData { rejected = true }
  try require(try rejected && Data(contentsOf: excessiveHistory) == excessiveHistoryBytes,
    "More than thirty retained history states are rejected before the database is changed")

  let oversizedHistory = directory.appendingPathComponent("oversized-history.sqlite")
  try store.backup(to: oversizedHistory)
  try codecSQL(oversizedHistory, """
    INSERT INTO history(description,created_at,document,name)
      SELECT replace(hex(zeroblob(16385)),'00','x'),'2026-01-02T00:00:00Z',document,'Resource policy'
      FROM project;
    """)
  let oversizedHistoryBytes = try Data(contentsOf: oversizedHistory)
  rejected = false
  do { _ = try PortfolioStore.openExisting(oversizedHistory) }
  catch StoreError.invalidData { rejected = true }
  try require(try rejected && Data(contentsOf: oversizedHistory) == oversizedHistoryBytes,
    "Oversized history text is rejected before Swift history strings are materialized")

  let unusedSeries = directory.appendingPathComponent("unused-series.sqlite")
  try store.backup(to: unusedSeries)
  try codecSQL(unusedSeries, """
    INSERT INTO quote_series(kind,owner)
      VALUES('security',replace(hex(zeroblob(1048576)),'00','x'));
    """)
  try require(try PortfolioStore.openExisting(unusedSeries).read() == document,
    "Unreferenced quote metadata is ignored while the referenced quote series remains readable")

  let oversizedSeries = directory.appendingPathComponent("oversized-series.sqlite")
  try store.backup(to: oversizedSeries)
  try codecSQL(oversizedSeries, """
    UPDATE quote_series SET owner=replace(hex(zeroblob(16385)),'00','x');
    """)
  let oversizedSeriesBytes = try Data(contentsOf: oversizedSeries)
  rejected = false
  do { _ = try PortfolioStore.openExisting(oversizedSeries) }
  catch StoreError.invalidData { rejected = true }
  try require(try rejected && Data(contentsOf: oversizedSeries) == oversizedSeriesBytes,
    "Oversized active series metadata is rejected before owner strings are materialized")
  return 5
}

private func checkCompactHistory(in directory: URL) throws -> Int {
  let url = directory.appendingPathComponent("compact-history.sqlite")
  let store = try PortfolioStore.createNew(url)
  let a = Price(date: "2025-01-01", value: "1")
  let c = Price(date: "2025-01-03", value: "3")
  var seed = PortfolioDocument(
    securities: [Security(id: "s", name: "Example", currency: "EUR", prices: [a, c])],
    accounts: [Account(id: "a", name: "Example cash", currency: "EUR")])
  // Incompressible synthetic metadata makes repeated full snapshots visible in file size.
  var generator: UInt64 = 1
  let payload = Data((0..<512_000).map { _ in
    generator = generator &* 6364136223846793005 &+ 1
    return UInt8(truncatingIfNeeded: generator >> 32)
  })
  seed.properties = ["fixture": payload.base64EncodedString()]
  try store.save(seed, name: "Seed", description: "First snapshot")
  let initialBytes = try storedFileBytes(url)
  var augmented = seed
  augmented.securities[0].prices.insert(Price(date: "2025-01-02", value: "2"), at: 1)
  augmented.securities[0].latest = Price(date: "2025-01-06", value: "6")
  augmented.securities[0].latestDetails = LatestQuoteDetails(volume: "150")
  augmented.exchangeRates = [
    ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: "1.02")
  ]
  try store.save(augmented, name: "Seed", description: "Backfill")
  var booked = augmented
  booked.securities.append(Security(id: "t", name: "Imported", currency: "EUR"))
  booked.transactions.append(Transaction(id: "deposit", ownerType: "account", ownerId: "a",
    type: "DEPOSIT", date: "2025-01-06", amount: "12.34", currency: "EUR", shares: "0"))
  try store.save(booked, name: "Seed", description: "Import")
  var latest = booked
  for value in 7...12 {
    latest.securities[0].latest?.value = String(value)
    try store.save(latest, name: "Seed", description: "Live quote")
  }
  let bytes = try storedFileBytes(url)
  try require(
    bytes < initialBytes * 3 && (try store.history().count) == 9,
    "Small quote and booking changes do not each grow SQLite by one full snapshot")

  let backup = directory.appendingPathComponent("compact-backup.sqlite")
  try store.backup(to: backup)
  let reopened = try PortfolioStore.openExisting(backup)
  try require(
    try reopened.read() == latest && PortfolioStore.readBackup(backup).document == latest,
    "A standalone backup preserves both compact history and the complete current snapshot")
  let revision = try reopened.info().revision
  var stale = false
  do { try reopened.undo(expectedRevision: revision - 1) } catch StoreError.conflict { stale = true }
  try require(stale && (try reopened.read()) == latest && !(try reopened.canRedo()),
    "A stale compact undo leaves the document and redo stack unchanged")
  for _ in 0..<6 { try reopened.undo() }
  try require(try reopened.read() == booked, "Undo restores the live quote without touching the ledger")
  try reopened.undo()
  try require(try reopened.read() == augmented, "Undo removes only the imported security and booking")
  try reopened.undo()
  try require(try reopened.read() == seed, "Undo restores the historical series, rates and latest fields exactly")
  for _ in 0..<8 { try reopened.redo() }
  try require(try reopened.read() == latest, "Redo restores the full sequence after reopening")

  try reopened.save(PortfolioDocument(), name: "Unrecorded", recordHistory: false)
  try reopened.undo()
  var prior = latest
  prior.securities[0].latest?.value = "11"
  try require(try reopened.read() == prior, "Unrecorded saves preserve the prior compact undo target")
  try reopened.undo()
  prior.securities[0].latest?.value = "10"
  try require(try reopened.read() == prior, "Earlier revisions still apply after an unrecorded save")
  let beforeNoOp = try reopened.info()
  let noop = try reopened.save(prior, name: beforeNoOp.name, expectedRevision: beforeNoOp.revision)
  try require(try noop == beforeNoOp.revision && reopened.canRedo(),
    "An identical save keeps the revision and redo stack")

  var edited = prior
  for i in 0..<36 {
    edited.transactions[0].note = "Booking note \(i)"
    edited.accounts[0].name = "Cash \(i)"
    edited.securities[0].prices[1].value = "\(i+1)"
    edited.dashboards = [Dashboard(id: "dash", name: "Dashboard \(i)")]
    edited.plans = [InvestmentPlan(id: "plan", name: "Plan \(i)", accountId: "a",
      start: "2025-01-06", amount: "12.34", type: "DEPOSIT", transactionIds: ["deposit"])]
    try reopened.save(edited, name: "Seed", description: "Edit \(i)")
  }
  try require(try reopened.history().count == 30 && !reopened.canRedo()
    && reopened.read() == edited, "Mixed edits retain the history limit and discard obsolete redo")
  let compacted = directory.appendingPathComponent("compacted.sqlite")
  try reopened.backup(to: compacted)
  let compactedBytes = try storedFileBytes(compacted)
  try require(compactedBytes < initialBytes * 3,
    "Thirty mixed edits share unchanged data after pruning and compact backup")
  try require(try storedBlob(compacted, sql: """
    SELECT CAST(count(*) AS BLOB) FROM document_fields
    WHERE NOT EXISTS (SELECT 1 FROM row_states WHERE id>=since AND (until IS NULL OR id<until))
    """) == Data("0".utf8), "Pruned and replaced revisions leave no unreferenced blocks")
  return 13
}

// URL resource values can be cached across a save; query the filesystem anew.
private func storedFileBytes(_ url: URL) throws -> Int {
  let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
  guard let size = attributes[.size] as? NSNumber else { throw StoreError.invalidData }
  return size.intValue
}

func storedBlob(_ url: URL, sql: String = "SELECT document FROM project WHERE id=1") throws -> Data {
  var db: OpaquePointer?
  guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
    sqlite3_close(db)
    throw StoreError.invalidData
  }
  defer { sqlite3_close(db) }
  var statement: OpaquePointer?
  guard
    sqlite3_prepare_v2(db, sql, -1, &statement, nil)
      == SQLITE_OK
  else { throw CheckFailure(description: "Codec SELECT: \(String(cString: sqlite3_errmsg(db)))") }
  defer { sqlite3_finalize(statement) }
  guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0)
  else { throw CheckFailure(description: "Codec ROW: \(String(cString: sqlite3_errmsg(db)))") }
  return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
}

func sqlBlob(_ data: Data) -> String {
  "X'" + data.map { String(format: "%02x", $0) }.joined() + "'"
}

func codecSQL(_ url: URL, _ sql: String) throws {
  var db: OpaquePointer?
  guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
    sqlite3_close(db)
    throw StoreError.invalidData
  }
  defer { sqlite3_close(db) }
  guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
  else { throw CheckFailure(description: "Codec SQL: \(String(cString: sqlite3_errmsg(db)))") }
}
