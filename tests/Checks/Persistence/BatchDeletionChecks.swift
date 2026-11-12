import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

func runBatchDeletionChecks() throws -> Int {
  var document = try parsePortfolioXML(
    String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8))
  let trade = Transaction(
    id: "batch-pair", ownerType: "portfolio", ownerId: document.portfolios[0].id, type: "BUY",
    date: "2025-02-01T12:00:00", amount: "100", currency: "EUR", shares: "1",
    securityId: document.securities[0].id)
  try LedgerCommands.upsert(trade, in: &document, peerAccountId: document.accounts[0].id)
  let paired = document.transactions.first { $0.crossEntryId != nil }!
  let peers = document.transactions.filter { $0.crossEntryId == paired.crossEntryId }
  let unpaired = document.transactions.first { $0.crossEntryId == nil }!
  let retained = document.transactions.first {
    $0.crossEntryId != paired.crossEntryId && $0.id != unpaired.id
  }!
  document.plans.append(
    InvestmentPlan(
      id: "selection-plan", name: "Test", accountId: document.accounts[0].id,
      start: "2025-01-01", amount: "10", type: "DEPOSIT",
      transactionIds: peers.map(\.id) + [unpaired.id, retained.id]))
  let original = document
  var count = 0
  for ids: Set<String> in [[], [paired.id, "missing-id"]] {
    var rejected = false
    do { try LedgerCommands.deleteTransactions(ids, in: &document) } catch { rejected = true }
    try require(
      rejected && document == original,
      "Ungültige Sammelauswahl verändert weder Buchungen noch Sparplanreferenzen")
    count += 1
  }
  let selected = Set(peers.map(\.id) + [unpaired.id])
  let removed = try LedgerCommands.deleteTransactions(selected, in: &document)
  try require(
    removed == peers.count + 1
      && document.transactions == original.transactions.filter { !selected.contains($0.id) },
    "Sammellöschung zählt doppelt ausgewählte Gegenbeine nur einmal und erhält andere Buchungen exakt"
  )
  count += 1
  try require(
    document.plans.last?.transactionIds == [retained.id],
    "Sammellöschung entfernt nur gelöschte Sparplanreferenzen")
  count += 1
  try LedgerCommands.validate(document)
  var singleSide = original
  let sideCount = try LedgerCommands.deleteTransactions([paired.id], in: &singleSide)
  try require(
    sideCount == peers.count
      && !singleSide.transactions.contains { $0.crossEntryId == paired.crossEntryId },
    "Auswahl eines Beins entfernt das vollständige Gegenbuchungspaar")
  count += 1
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "batch-delete-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = try PortfolioStore.createNew(directory.appendingPathComponent("portfolio.sqlite"))
  let revision = try store.save(original, name: "Vorher")
  let nextRevision = try store.save(
    document, name: "Nachher", description: "Sammellöschung", expectedRevision: revision)
  try require(
    nextRevision == revision + 1 && (try store.read()) == document,
    "Alle entfernten Buchungen werden in genau einer SQLite-Revision gespeichert")
  count += 1
  try store.undo(expectedRevision: nextRevision)
  try require(
    (try store.read()) == original,
    "Ein Rückgängig stellt sämtliche Beine und Sparplanreferenzen wieder her")
  count += 1
  try store.redo(expectedRevision: try store.info().revision)
  try require(
    (try store.read()) == document, "Ein Wiederholen entfernt wieder dieselbe vollständige Auswahl")
  count += 1
  return count
}

struct BatchDeletionCheckSuite: CheckSuite {
  static let module: CheckModule = .persistence
  static let name = "persistence.batchdeletion"
  static func run() async throws -> Int { try runBatchDeletionChecks() }
}
