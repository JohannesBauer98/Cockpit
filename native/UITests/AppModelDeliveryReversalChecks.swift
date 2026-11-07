@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelDeliveryReversalChecks() throws -> Int {
  var count = 0
  func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try value() else { throw CheckFailure(description: message) }
    count += 1
  }
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
    "vermoegen-delivery-reversal-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("deliveries.sqlite"))
  let security = Security(id: "asset", name: "Testwert", currency: "EUR")
  let depot = Portfolio(id: "depot", name: "Testdepot")
  let delivery = PortfolioCore.Transaction(
    id: "delivery", ownerType: "portfolio", ownerId: depot.id, type: "DELIVERY_INBOUND",
    date: "2025-01-02T09:00:00", amount: "108", currency: "EUR", shares: "2",
    securityId: security.id, note: "Sichtbare Herkunft",
    units: [
      TransactionUnit(type: "FEE", amount: "3", currency: "EUR"),
      TransactionUnit(type: "TAX", amount: "5", currency: "EUR"),
    ])
  let initial = PortfolioDocument(
    securities: [security], portfolios: [depot], transactions: [delivery])
  try store.save(initial, name: "Lieferrichtung", recordHistory: false)
  let model = AppModel(store: store)
  let stamp = DocumentStamp(model)
  let preview = try previewDeliveryReversal(model.document, transactionId: delivery.id)
  try expect(preview.after.type == "DELIVERY_OUTBOUND" && preview.after.amount == "92"
    && preview.grossAmount == "100", "Delivery review preserves gross and recomputes net")
  try expect(!model.commitDeliveryReversal(preview,
    expected: DocumentStamp(identity: UUID(), revision: stamp.revision)),
    "Delivery review rejects another project with the same revision")
  try expect(model.updateDocument("Zwischenzeitliche Änderung") { $0.portfolios[0].name = "Geändert" },
    "An intervening document edit persists")
  try expect(!model.commitDeliveryReversal(preview, expected: stamp)
    && (try store.snapshot().document.transactions) == [delivery],
    "Stale delivery review cannot change the current transaction")
  let current = try previewDeliveryReversal(model.document, transactionId: delivery.id)
  try expect(model.commitDeliveryReversal(current, expected: DocumentStamp(model)),
    "Current delivery review commits in the real store")
  let committed = try PortfolioStore.openExisting(store.url).snapshot().document
  try expect(committed.transactions == [current.after] && committed.accounts.isEmpty
    && (try store.history().count) == 2,
    "Reversal updates only the existing delivery with no cash leg and one history step")
  let exported = try parsePortfolioXML(exportPortfolioXML(committed))
  try expect(exported.transactions.count == 1 && exported.transactions[0].id == delivery.id
    && exported.transactions[0].units == delivery.units && exported.transactions[0].note == delivery.note,
    "The new direction exports with original ID, note and ordered units")
  model.undo()
  try expect(try store.snapshot().document.transactions == [delivery],
    "One undo restores the original delivery")
  model.redo()
  try expect(try store.snapshot().document == committed, "One redo restores the reversal")
  return count
}

struct AppModelDeliveryReversalChecksScenario: ViewCheckSuite {
  static let name = "session.appmodeldeliveryreversalchecks"
  static func run() throws { count += try runAppModelDeliveryReversalChecks() }
}
