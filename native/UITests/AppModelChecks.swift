import ReferenceCases
@testable import VermoegenApp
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
    accounts: [Account(id: "eur", name: "Testkonto", currency: "EUR"),
      Account(id: "chf", name: "Testkonto CHF", currency: "CHF")],
    portfolios: [Portfolio(id: "depot", name: "Testdepot", referenceAccountId: "eur")])
  try store.save(seed, name: "Synthetischer Import", description: "Fixture", recordHistory: false)
  let model = AppModel(store: store)
  try expect(model.databaseReady && model.activeDatabaseURL == store.url,
    "AppModel uses the injected isolated SQLite workspace")
  let baseline = try encoded(store.snapshot().document)
  let revision = model.documentRevision
  let identity = model.documentIdentity
  let context = ImportContext(accountId: "eur", portfolioId: "depot", accountCurrency: "EUR")
  let refundText = try String(contentsOf: ReferenceCase(id: "pdf/fintechgroupbank-refund").file("input/FinTechKauf10"), encoding: .utf8)
  let refundBatch = parsePDFBatch([PDFImportInput(id: "refund", filename: "refund.pdf", text: refundText)], context: context)
  let refundPreview = assembleImportBatch(refundBatch, including: ["refund"]).preview
  try expect(refundPreview.errors.isEmpty && refundPreview.transactions.count == 3, "The Flatex settlement contains the two purchase sides and its refund")
  let refund = refundPreview.transactions.first { $0.type == "TAX_REFUND" }!
  var seededRefund = seed
  seededRefund.securities = refundPreview.securities
  seededRefund.transactions = [refund]
  let refundStore = try PortfolioStore.createNew(directory.appendingPathComponent("refund.sqlite"))
  try refundStore.save(seededRefund, name: "Refund", description: "Fixture", recordHistory: false)
  let refundModel = AppModel(store: refundStore)
  var refundContext = context
  refundContext.existingSecurities = seededRefund.securities
  let repeatedRefund = parsePDFBatch([PDFImportInput(id: "refund", filename: "refund.pdf", text: refundText)], context: refundContext)
  var review = PDFImportReview(repeatedRefund, including: ["refund"], findDuplicates: refundModel.duplicateImportIds)
  try expect(review.count == 0 && review.duplicates.count == 3, "A duplicate refund deselects the entire settlement")
  let selectedRefund = review.selection.preview.transactions.first { $0.type == "TAX_REFUND" }!.id
  review.setDuplicate(selectedRefund, included: true)
  try expect(review.count == 3 && refundModel.commitImport(review.selection.preview, includingDuplicates: [selectedRefund],
    expectedRevision: refundModel.documentRevision, expectedIdentity: refundModel.documentIdentity), "Explicitly including the duplicate refund commits the whole settlement")
  let roundTrip = try parsePortfolioXML(exportPortfolioXML(refundStore.snapshot().document))
  try expect(roundTrip.transactions.count == 4 && roundTrip.transactions.filter({ $0.type == "TAX_REFUND" }).count == 2,
    "The settlement remains intact after SQLite save and PP XML exchange")
  refundModel.undo()
  try expect(try refundStore.snapshot().document.transactions.map(\.id) == [refund.id], "One undo removes the related purchase and refund together")
  let header = "Datum;Typ;Betrag;Währung;Wertpapier;ISIN;Stück;Gebühren;Steuern;Bruttobetrag;Bruttowährung;Wechselkurs"
  let valid = "2025-06-03;BUY;102;EUR;Synthetische USD-Aktie;US0000000001;1;1;2;110;USD;0.9"
  let invalid = "2025-06-04;BUY;102;EUR;Synthetische USD-Aktie;US0000000001;1;1;2;110;USD;0"
  let mixed = parseCSV(header + "\n" + valid + "\n" + invalid, context: context)
  try expect(!mixed.errors.isEmpty && mixed.transactions.count == 2,
    "A mixed CSV preview retains the valid pair and reports the invalid FX rate")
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

  let saleTargets = BookingImportTargets(accountId: "eur", portfolioId: "depot")
  let sale = parseCSV(header + "\n"
    + "2025-06-04;SELL;46.5;EUR;Synthetische USD-Aktie;US0000000001;0.5;1;2;55;USD;0.9",
    context: try saleTargets.context(in: model.document))
  try expect(sale.errors.isEmpty && sale.securities.isEmpty && sale.transactions.count == 2,
    "FX sale resolves the existing foreign security and its selected cash target")
  try expect(model.commitImport(sale, expectedRevision: model.documentRevision,
    expectedIdentity: model.documentIdentity), "The application commits the foreign-currency sale")
  let sold = try store.snapshot().document
  let saleTrade = sold.transactions.first { $0.ownerType == "portfolio" && $0.type == "SELL" }
  try expect(sold.transactions.count == 4 && sold.securities.count == 1
    && saleTrade?.amount == "46.5"
    && saleTrade?.units.first(where: { $0.type == "GROSS_VALUE" })?.amount == "49.5"
    && sold.transactions.first(where: { $0.ownerType == "account" && $0.type == "SELL" })?.ownerId == "eur",
    "Persisted sale credits EUR net proceeds and retains gross less costs")

  let swissTargets = BookingImportTargets(accountId: "chf", portfolioId: "depot")
  let swiss = parseCSV(header + "\n"
    + "2025-06-05;BUY;102;CHF;Synthetische USD-Aktie;US0000000001;1;1;2;110;USD;0.9",
    context: try swissTargets.context(in: model.document))
  try expect(swiss.errors.isEmpty && swiss.transactions.count == 2,
    "The selected CHF account allows a USD security independently of the EUR portfolio reference")
  try expect(model.commitImport(swiss, expectedRevision: model.documentRevision,
    expectedIdentity: model.documentIdentity), "The application commits a USD purchase funded in CHF")
  let boughtInCHF = try store.snapshot().document
  try expect(boughtInCHF.transactions.count == 6 && boughtInCHF.securities.count == 1
    && boughtInCHF.transactions.contains { $0.ownerId == "chf" && $0.currency == "CHF" && $0.amount == "102" },
    "The additional purchase is bound to the explicitly selected CHF account")
  let exchange = try parsePortfolioXML(exportPortfolioXML(boughtInCHF))
  try expect(exchange.transactions.filter { $0.currency == "CHF" }.count == 2
    && exchange.transactions.filter { $0.type == "SELL" }.count == 2,
    "Both imported sale and CHF purchase remain paired through XML interchange")

  let deliveryStore = try PortfolioStore.createNew(directory.appendingPathComponent("delivery.sqlite"))
  let deliverySeed = PortfolioDocument(portfolios: [Portfolio(id: "standalone", name: "Ohne Konto")])
  try deliveryStore.save(deliverySeed, name: "Depot ohne Konto", description: "Fixture", recordHistory: false)
  let deliveryModel = AppModel(store: deliveryStore)
  let deliveryTargets = BookingImportTargets(accountId: nil, portfolioId: "standalone")
  try expect((try? deliveryTargets.context(in: deliverySeed)) == nil
    && (try? BookingImportTargets(accountId: "removed", portfolioId: "standalone")
      .context(in: deliverySeed, allowPortfolioOnly: true)) == nil
    && (try? BookingImportTargets(accountId: nil, portfolioId: "removed")
      .context(in: deliverySeed, allowPortfolioOnly: true)) == nil,
    "Portfolio-only CSV does not weaken default account or stale target checks")
  let deliveryContext = try deliveryTargets.context(in: deliverySeed, allowPortfolioOnly: true)
  let delivery = parseCSV(header + "\n"
    + "2025-06-03;DELIVERY_INBOUND;102;EUR;Synthetische USD-Aktie;US0000000001;1;1;2;110;USD;0.9",
    context: deliveryContext)
  try expect(delivery.errors.isEmpty && delivery.transactions.count == 1
    && delivery.transactions.first?.crossEntryId == nil,
    "A delivery preview has one portfolio booking without a synthetic account or cash pair")
  try expect(deliveryModel.commitImport(delivery, expectedRevision: deliveryModel.documentRevision,
    expectedIdentity: deliveryModel.documentIdentity), "The application commits delivery without any account")
  let delivered = try deliveryStore.snapshot().document
  try expect(delivered.accounts.isEmpty && delivered.transactions.count == 1
    && delivered.transactions.first?.ownerId == "standalone" && delivered.securities.count == 1,
    "SQLite stores the standalone delivery without inventing an account")
  let deliveredXML = try parsePortfolioXML(exportPortfolioXML(delivered))
  try expect(deliveredXML.accounts.isEmpty && deliveredXML.transactions.first?.units == delivered.transactions.first?.units,
    "A standalone FX delivery survives PP XML export and reimport")
  let missingCash = parseCSV(header + "\n" + valid, context: deliveryContext)
  try expect(!missingCash.errors.isEmpty
    && !deliveryModel.commitImport(missingCash, expectedRevision: deliveryModel.documentRevision,
      expectedIdentity: deliveryModel.documentIdentity)
    && (try encoded(deliveryStore.snapshot().document)) == encoded(delivered),
    "A cash-requiring purchase remains rejected in the account-free delivery workflow")
  deliveryModel.undo()
  try expect(deliveryModel.document.accounts.isEmpty && deliveryModel.document.transactions.isEmpty
    && deliveryModel.document.securities.isEmpty, "Undo atomically removes delivery and its security")
  deliveryModel.redo()
  try expect(try encoded(PortfolioStore.openExisting(deliveryStore.url).snapshot().document) == encoded(delivered),
    "Redo and independently reopened SQLite preserve the entire standalone delivery")
  return checks
}

struct AppModelChecksScenario: ViewCheckSuite {
  static let name = "session.appmodelchecks"
  static func run() throws { count += try runAppModelChecks() }
}
