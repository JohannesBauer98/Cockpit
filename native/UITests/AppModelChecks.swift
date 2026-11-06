import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelChecks() throws -> Int {
  var checks = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    checks += 1
  }
  func encoded(_ document: PortfolioDocument) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try encoder.encode(document)
  }
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "vermoegen-app-import-" + UUID().uuidString, isDirectory: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = try PortfolioStore.createNew(directory.appendingPathComponent("import.sqlite"))
  let seed = PortfolioDocument(
    accounts: [Account(id: "eur", name: "Testkonto", currency: "EUR")],
    portfolios: [Portfolio(id: "depot", name: "Testdepot", referenceAccountId: "eur")])
  try store.save(seed, name: "Synthetischer Import", description: "Fixture", recordHistory: false)
  let model = AppModel(store: store)
  try expect(model.databaseReady && model.activeDatabaseURL == store.url,
    "AppModel uses the injected isolated SQLite workspace")
  let baseline = try encoded(store.snapshot().document)
  let revision = model.documentRevision
  let identity = model.documentIdentity
  let context = ImportContext(accountId: "eur", portfolioId: "depot", accountCurrency: "EUR")
  let header = "Datum;Typ;Betrag;Währung;Wertpapier;ISIN;Stück;Gebühren;Steuern;Bruttobetrag;Bruttowährung;Wechselkurs"
  let valid = "2025-06-03;BUY;102;EUR;Synthetische USD-Aktie;US0000000001;1;1;2;110;USD;0.9"
  let invalid = "2025-06-04;SELL;102;EUR;Synthetische USD-Aktie;US0000000001;1;1;2;110;USD;0.9"
  let mixed = parseCSV(header + "\n" + valid + "\n" + invalid, context: context)
  try expect(!mixed.errors.isEmpty && mixed.transactions.count == 2,
    "A mixed CSV preview retains the valid pair and reports the unsupported FX row")
  try expect(!model.commitImport(mixed, expectedRevision: revision, expectedIdentity: identity),
    "AppModel refuses an erroneous CSV preview even when it has valid transactions")
  try expect(try encoded(store.snapshot().document) == baseline
    && model.documentRevision == revision && store.history().isEmpty,
    "Rejected mixed import leaves persisted contents, revision and undo history unchanged")
  let preview = parseCSV(header + "\n" + valid, context: context)
  try expect(preview.errors.isEmpty && preview.transactions.count == 2,
    "The independently verified USD purchase produces a valid import pair")
  try expect(!model.commitImport(preview, expectedRevision: revision, expectedIdentity: UUID()),
    "Import cannot cross a project identity boundary")
  try expect(!model.commitImport(preview, expectedRevision: revision - 1, expectedIdentity: identity),
    "Import rejects a stale document revision")
  try expect(try encoded(store.snapshot().document) == baseline,
    "Rejected stale imports leave SQLite unchanged")
  try expect(model.commitImport(preview, expectedRevision: revision, expectedIdentity: identity),
    "AppModel commits the valid FX purchase")
  let committed = try store.snapshot().document
  let trade = committed.transactions.first { $0.ownerType == "portfolio" }
  let gross = trade?.units.first { $0.type == "GROSS_VALUE" }
  try expect(committed.transactions.count == 2 && committed.securities.first?.currency == "USD"
    && trade?.amount == "102" && gross?.amount == "99" && gross?.forexAmount == "110"
    && gross?.forexCurrency == "USD" && gross?.exchangeRate == "0.9",
    "SQLite retains USD security, EUR net, original FX gross and both booking sides")
  try expect(try store.history().count == 1 && model.documentRevision == revision + 1,
    "The paired purchase is one atomic revision and undo step")
  let reopened = try PortfolioStore.openExisting(store.url)
  try expect(try encoded(reopened.snapshot().document) == encoded(committed),
    "A separately opened SQLite store reads the complete committed FX transaction")
  let parsed = try parsePortfolioXML(exportPortfolioXML(committed))
  try expect(parsed.transactions.count == 2 && parsed.securities.first?.currency == "USD"
    && parsed.transactions.first(where: { $0.ownerType == "portfolio" })?.units == trade?.units,
    "Committed FX pair and units survive PP XML export and reimport")
  let committedRevision = model.documentRevision
  try expect(!model.commitImport(preview, expectedRevision: committedRevision,
    expectedIdentity: identity), "Duplicate import does not create a second purchase")
  try expect(try encoded(store.snapshot().document) == encoded(committed)
    && model.documentRevision == committedRevision, "Duplicate refusal leaves the saved revision intact")
  model.undo()
  try expect(model.document.transactions.isEmpty && model.document.securities.isEmpty
    && model.redoAvailable, "Undo removes both purchase sides and its new security together")
  model.redo()
  try expect(try encoded(store.snapshot().document) == encoded(committed),
    "Redo restores the entire persisted purchase")
  return checks
}
