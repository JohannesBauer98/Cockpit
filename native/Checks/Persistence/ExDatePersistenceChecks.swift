import Foundation
import PortfolioCore
import PortfolioPersistence

func runExDatePersistenceChecks() throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  var document = PortfolioDocument(accounts: [Account(id: "cash", name: "Cash", currency: "EUR")])
  let transaction = Transaction(
    id: "dividend", ownerType: "account", ownerId: "cash", type: "DIVIDENDS",
    date: "2025-01-09T15:20:00", amount: "12.34", currency: "EUR", shares: "0",
    exDate: "2025-01-05T12:34:56.123456789")
  try LedgerCommands.upsert(transaction, in: &document)
  try check(
    document.transactions[0].exDate == transaction.exDate,
    "Ex-date preserves original LocalDateTime precision through ledger update")
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "ex-date-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = try PortfolioStore.createNew(directory.appendingPathComponent("portfolio.sqlite"))
  let before = try store.save(document, name: "Ex-Datum")
  try check(
    try store.read().transactions[0].exDate == transaction.exDate,
    "SQLite retains exact optional ex-date")
  for date in [
    "2025-02-30T00:00:00", "2025-01-05T24:00:00", "2025-01-05", "2025-01-05T12:34:56.1234567890",
  ] {
    var invalid = document
    invalid.transactions[0].exDate = date
    var rejected = false
    do { _ = try store.save(invalid, name: "Invalid", expectedRevision: before) } catch {
      rejected = true
    }
    try check(
      rejected && (try store.info().revision) == before && (try store.read()) == document,
      "Invalid ex-date rejects complete SQLite transaction without revision change")
  }
  var removed = document
  removed.transactions[0].exDate = nil
  let after = try store.save(removed, name: "Entfernt", expectedRevision: before)
  try check(
    try store.read().transactions[0].exDate == nil, "Explicitly removed ex-date persists as nil")
  try store.undo(expectedRevision: after)
  try check(try store.read() == document, "Undo restores original nanosecond ex-date")
  try store.redo(expectedRevision: store.info().revision)
  try check(try store.read() == removed, "Redo removes only optional ex-date again")
  return count
}

struct ExDatePersistenceCheckSuite: CheckSuite {
  static let module: CheckModule = .persistence
  static let name = "persistence.exdatepersistence"
  static func run() async throws -> Int { try runExDatePersistenceChecks() }
}
