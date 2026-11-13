import Foundation
import PortfolioCore
import PortfolioPersistence

/// Compare branching, pruning and repeated states with an independent in-memory
/// undo/redo model. Two connections deliberately keep different cached tips.
func checkRowStorageTransitions(in directory: URL) throws -> Int {
  let url = directory.appendingPathComponent("row-transitions.sqlite")
  let first = try PortfolioStore.createNew(url)
  let second = try PortfolioStore.openExisting(url)
  struct State: Equatable {
    var document: PortfolioDocument
    var name: String
  }
  var current = State(document: PortfolioDocument(), name: "Model")
  try first.save(current.document, name: current.name, recordHistory: false)
  var undo: [State] = [], redo: [State] = [], seen = [current]
  var random: UInt64 = 0x526F7753746F7265
  func next(_ bound: Int) -> Int {
    random = random &* 6364136223846793005 &+ 1442695040888963407
    return Int((random >> 32) % UInt64(bound))
  }
  var checks = 0
  for step in 0..<300 {
    let store = step.isMultiple(of: 2) ? first : second
    let action = next(10)
    if action == 0 && !undo.isEmpty {
      redo.append(current)
      current = undo.removeLast()
      try store.undo()
    } else if action == 1 && !redo.isEmpty {
      undo.append(current)
      current = redo.removeLast()
      try store.redo()
    } else {
      var target = current
      switch action {
      case 2: target = seen[next(seen.count)]
      case 3: break // No-op must retain both stacks.
      case 4: target.name = "Name \(next(5))"
      default:
        let price = Price(date: "2025-01-02", value: "\(next(100)).12345678")
        target.document.securities = [Security(id: "s", name: "Asset \(next(3))", currency: "EUR",
          prices: [price, Price(date: "2025-01-01", value: "1.00"), price], latest: price)]
        target.document.exchangeRates = next(2) == 0 ? nil : [
          ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: price.value)]
        target.document.properties = ["note": "Unicode ä / \u{0000} / \(next(3))"]
      }
      let record = next(4) != 0
      let revision = try store.info().revision
      try store.save(target.document, name: target.name, recordHistory: record, expectedRevision: revision)
      if target != current {
        if record { undo.append(current) }
        if undo.count > 30 { undo.removeFirst(undo.count - 30) }
        redo = []
        current = target
        seen.append(target)
      }
    }
    let snapshot = try store.snapshot()
    try require(snapshot.document == current.document && snapshot.info.name == current.name,
      "Row state matches the independent model after transition \(step)")
    try require(try store.history().count == undo.count && store.canRedo() == !redo.isEmpty,
      "History stacks match the independent model after transition \(step)")
    checks += 2
  }
  // Visit every retained version, including old states that were not selected
  // by the generated actions, to catch over-aggressive interval collection.
  while !undo.isEmpty {
    redo.append(current)
    current = undo.removeLast()
    try first.undo()
    let snapshot = try first.snapshot()
    try require(snapshot.document == current.document && snapshot.info.name == current.name,
      "Every retained undo state matches the independent model")
    checks += 1
  }
  while !redo.isEmpty {
    undo.append(current)
    current = redo.removeLast()
    try second.redo()
    let snapshot = try second.snapshot()
    try require(snapshot.document == current.document && snapshot.info.name == current.name,
      "Every retained redo state matches the independent model")
    checks += 1
  }
  for table in ["document_fields", "quote_values"] {
    try require(try storedBlob(url, sql: """
      SELECT CAST(count(*) AS BLOB) FROM \(table)
      WHERE NOT EXISTS (SELECT 1 FROM row_states WHERE id>=since AND (until IS NULL OR id<until))
      """) == Data("0".utf8), "Branching and pruning leave no unreferenced versions in \(table)")
    checks += 1
  }
  // Fail after inserting new row versions, then retry on the same connection.
  var changed = current.document
  changed.properties = ["rollback": "New row versions must be rolled back"]
  try codecSQL(url, "CREATE TRIGGER reject_project BEFORE INSERT ON project BEGIN SELECT RAISE(ABORT,'injected failure'); END;")
  let bytes = try Data(contentsOf: url)
  var rejected = false
  do { try first.save(changed, name: "Rejected") } catch StoreError.sqlite { rejected = true }
  try require(try rejected && Data(contentsOf: url) == bytes,
    "A failure after row insertion rolls back the entire database byte for byte")
  try codecSQL(url, "DROP TRIGGER reject_project;")
  try first.save(changed, name: "Retried")
  try require(try first.read() == changed, "A rolled-back cached tip does not poison the next save")
  try first.undo()
  try require(try first.read() == current.document, "Undo after a failed and retried save restores the model state")
  return checks + 3
}

func checkRowStorageIdentity(in directory: URL) throws -> Int {
  let seed = directory.appendingPathComponent("row-identity.sqlite")
  let store = try PortfolioStore.createNew(seed)
  let document = PortfolioDocument(securities: [Security(id: "s", name: "Asset", currency: "EUR",
    prices: [Price(date: "2025-01-01", value: "1.12345678")])])
  try store.save(document, name: "Identity", recordHistory: false)
  let corruptions = [
    "UPDATE document_fields SET item='wrong-key' WHERE field='securities' AND position=0;",
    "UPDATE document_fields SET position=0 WHERE field='$latest';",
    "UPDATE document_fields SET position=0 WHERE field='baseCurrency';",
    "UPDATE quote_values SET occurrence=7;",
    "UPDATE quote_values SET occurrence=-1 WHERE series IN (SELECT id FROM quote_series WHERE kind='fx');",
    "UPDATE quote_series SET owner='[\"EUR\", \"USD\"]' WHERE kind='fx';"
  ]
  // FX owner identity is canonical JSON, including escaping and whitespace.
  var withFX = document
  withFX.exchangeRates = [ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.1")]
  try store.save(withFX, name: "Identity", recordHistory: false)
  for (index, corruption) in corruptions.enumerated() {
    let url = directory.appendingPathComponent("row-identity-damaged-\(index).sqlite")
    try store.backup(to: url)
    try codecSQL(url, corruption)
    let bytes = try Data(contentsOf: url)
    var rejected = false
    do { _ = try PortfolioStore.openExisting(url) } catch StoreError.invalidData { rejected = true }
    try require(try rejected && Data(contentsOf: url) == bytes,
      "Malformed storage identity \(index) is rejected before a later edit can damage the document")
    var backupRejected = false
    do { _ = try PortfolioStore.readBackup(url) } catch StoreError.invalidData { backupRejected = true }
    try require(backupRejected, "Read-only backup validation rejects malformed storage identity \(index)")
  }
  return corruptions.count * 2
}
