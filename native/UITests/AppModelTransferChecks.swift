@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelTransferChecks() throws -> Int {
  var count = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    count += 1
  }
  func encoded(_ document: PortfolioDocument) throws -> Data {
    let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
    return try encoder.encode(document)
  }
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent("vermoegen-transfer-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = try PortfolioStore.createNew(directory.appendingPathComponent("transfers.sqlite"))
  let seed = PortfolioDocument(
    securities: [Security(id: "usd-security", name: "USD Aktie", currency: "USD", isin: "US0000000001")],
    accounts: [Account(id: "eur", name: "Konto", currency: "EUR"), Account(id: "usd", name: "Konto", currency: "USD")],
    portfolios: [Portfolio(id: "source", name: "Depot"), Portfolio(id: "destination", name: "Depot")],
    transactions: [Transaction(id: "opening", ownerType: "portfolio", ownerId: "source", type: "DELIVERY_INBOUND",
      date: "2025-01-01T00:00:00", amount: "110", currency: "USD", shares: "1", securityId: "usd-security")])
  try store.save(seed, name: "Transferfixture", description: "Öffentlich synthetisch", recordHistory: false)
  let model = AppModel(store: store)
  let initial = try encoded(model.document)
  let targets = BookingImportTargets(accountId: "usd", portfolioId: nil)
  let context = try targets.context(in: model.document)
  let mapping = CSVMapping(transferTargets: try targets.csvTransfers(in: model.document,
    mode: .account, secondaryAccountId: "eur", secondaryPortfolioId: nil))
  try expect((try? targets.csvTransfers(in: model.document, mode: .account, secondaryAccountId: "usd", secondaryPortfolioId: nil)) == nil
    && (try? targets.csvTransfers(in: model.document, mode: .account, secondaryAccountId: "removed", secondaryPortfolioId: nil)) == nil,
    "Cash transfer UI rejects identical and removed targets even with equal names")
  let header = "Datum;Typ;Betrag;Währung;Bruttobetrag;Bruttowährung;Wechselkurs;Notiz"
  let row = "2025-06-03;TRANSFER_IN;99;EUR;110;USD;0.9;Fremdwährungsumbuchung"
  let cash = parseCSV(header + "\n" + row, context: context, mapping: mapping)
  try expect(cash.errors.isEmpty && cash.transactions.count == 2 && cash.securities.isEmpty,
    "Typed target selection creates an incoming FX cash pair without securities")
  let source = cash.transactions.first { $0.type == "TRANSFER_OUT" }
  let target = cash.transactions.first { $0.type == "TRANSFER_IN" }
  try expect(source?.ownerId == "eur" && source?.amount == "99" && source?.currency == "EUR"
    && target?.ownerId == "usd" && target?.amount == "110" && target?.currency == "USD"
    && source?.crossEntryId != nil && source?.crossEntryId == target?.crossEntryId
    && source?.units.first?.forexAmount == "110" && target?.units.isEmpty == true,
    "Incoming CSV transfer reverses owners and preserves original FX amounts")
  let bad = row.replacingOccurrences(of: ";0.9;", with: ";0;")
  let mixed = parseCSV(header + "\n" + row + "\n" + bad, context: context, mapping: mapping)
  try expect(!mixed.errors.isEmpty && !model.commitImport(mixed, expectedRevision: model.documentRevision, expectedIdentity: model.documentIdentity),
    "Erroneous mixed transfer cannot commit its valid pair")
  try expect(try encoded(store.snapshot().document) == initial && store.history().isEmpty,
    "Rejected transfer preserves SQLite and history")
  try expect(model.commitImport(cash, expectedRevision: model.documentRevision, expectedIdentity: model.documentIdentity),
    "Application commits both cash sides atomically")
  let committed = try store.snapshot().document
  try expect(committed.transactions.count == 3 && committed.securities.count == 1 && (try store.history().count) == 1,
    "Cash transfer is one undo step without orphan securities")
  let exchange = try parsePortfolioXML(exportPortfolioXML(committed))
  try expect(exchange.transactions.filter { $0.ownerType == "account" }.count == 2
    && exchange.transactions.first(where: { $0.id == source?.id })?.units == source?.units,
    "Cash pair survives PP XML interchange")
  try expect(!model.commitImport(cash, expectedRevision: model.documentRevision, expectedIdentity: model.documentIdentity),
    "Duplicate detection rejects the complete pair")
  model.undo()
  try expect(try encoded(store.snapshot().document) == initial, "Undo preserves the existing holding")
  model.redo()
  try expect(try encoded(PortfolioStore.openExisting(store.url).snapshot().document) == encoded(committed),
    "Cash redo survives independent SQLite reopen")

  let depots = BookingImportTargets(accountId: nil, portfolioId: "source")
  let depotContext = try depots.context(in: model.document, allowPortfolioOnly: true)
  let depotMapping = CSVMapping(transferTargets: try depots.csvTransfers(in: model.document,
    mode: .portfolio, secondaryAccountId: nil, secondaryPortfolioId: "destination"))
  try expect((try? depots.csvTransfers(in: model.document, mode: .portfolio, secondaryAccountId: nil, secondaryPortfolioId: "source")) == nil,
    "Portfolio transfer UI rejects the same depot twice")
  let transfer = parseCSV("Datum;Typ;Betrag;Währung;Wertpapier;ISIN;Stück\n2025-06-04;TRANSFER_IN;110;USD;USD Aktie;US0000000001;1",
    context: depotContext, mapping: depotMapping)
  try expect(transfer.errors.isEmpty && transfer.transactions.count == 2 && transfer.securities.isEmpty && !transfer.warnings.isEmpty,
    "Portfolio transfer needs no account and explains original IN direction")
  try expect(transfer.transactions.first(where: { $0.type == "TRANSFER_OUT" })?.ownerId == "source"
    && transfer.transactions.first(where: { $0.type == "TRANSFER_IN" })?.ownerId == "destination",
    "Portfolio transfer uses explicit source and receiving depot")
  try expect(model.commitImport(transfer, expectedRevision: model.documentRevision, expectedIdentity: model.documentIdentity),
    "Application commits the linked portfolio transfer")
  let transferred = try store.snapshot().document
  try expect(transferred.transactions.count == 5 && transferred.securities.count == 1,
    "Portfolio transfer reuses existing security without extra cash bookings")
  model.undo()
  try expect(try encoded(store.snapshot().document) == encoded(committed), "Undo restores exact pre-transfer state")
  model.redo()
  try expect(try encoded(PortfolioStore.openExisting(store.url).snapshot().document) == encoded(transferred),
    "Redo durably restores both portfolio entries")
  return count
}

struct AppModelTransferChecksScenario: ViewCheckSuite {
  static let name = "session.appmodeltransferchecks"
  static func run() throws { count += try runAppModelTransferChecks() }
}
