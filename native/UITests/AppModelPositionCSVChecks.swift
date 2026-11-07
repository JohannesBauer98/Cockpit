import ReferenceCases
@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelPositionCSVChecks() throws -> Int {
  var count = 0
  func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try value() else { throw CheckFailure(description: message) }
    count += 1
  }

  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
    "vermoegen-position-csv-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("positions.sqlite"))
  let xml = try String(contentsOf: ReferenceCase(id: "xml/xml-trivia").file("input/xml-trivia"), encoding: .utf8)
  let seed = try parsePortfolioXML(xml)
  try store.save(seed, name: "Bestandslistenprüfung", recordHistory: false)
  let model = AppModel(store: store)
  let identity = model.documentIdentity
  let revision = model.documentRevision
  let mapping = PositionCSVMapping(decimalSeparator: ",")
  let csv = """
    Datum;Wertpapiername;Währung;Wert;Stück;Notiz;Kursdatum;Kurs
    2025-07-01;Synthetische Beispielaktie;EUR;250,50;2;Testkauf;2025-07-01;125,25
    2025-07-02;Synthetischer neuer Titel;EUR;100;4;;2025-07-02;25
    """
  func preview(_ input: String = csv) -> PositionCSVPreview {
    parsePositionCSV(input, document: model.document, account: seed.accounts[0],
      portfolio: seed.portfolios[0], mapping: mapping)
  }
  let reviewed = preview()
  try expect(reviewed.errors.isEmpty && reviewed.transactions.count == 4
    && reviewed.securities.count == 1 && reviewed.securityUpdates.count == 1,
    "Two purchases include their cash counterparts, new security and existing quote update")
  try expect(!model.commitPositionCSV(reviewed, expectedRevision: revision, expectedIdentity: UUID()),
    "Position import requires the original project identity")
  try expect(!model.commitPositionCSV(reviewed, expectedRevision: revision + 1, expectedIdentity: identity),
    "Position import requires the original revision")
  let mixed = preview(csv + "\n2025-07-03;Ungültiger Titel;USD;50;1;;;")
  try expect(!mixed.errors.isEmpty
    && !model.commitPositionCSV(mixed, expectedRevision: revision, expectedIdentity: identity),
    "Valid position rows cannot commit alongside an invalid row")
  try expect(try store.snapshot().document == seed && store.history().isEmpty,
    "Rejected imports preserve the SQLite document and undo history")

  try expect(model.commitPositionCSV(reviewed, expectedRevision: revision, expectedIdentity: identity),
    "Reviewed position list commits")
  let saved = try PortfolioStore.openExisting(store.url).snapshot().document
  let purchases = saved.transactions.filter { row in reviewed.transactions.contains { $0.id == row.id } }
  let debits = purchases.filter { $0.ownerType == "account" }
  func amount(_ value: String) -> Decimal? { Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) }
  try expect(purchases.count == 4 && debits.count == 2
    && Set(debits.map { amount($0.amount) }) == [amount("100"), amount("250.5")]
    && debits.allSatisfy { $0.type == "BUY" && $0.ownerId == seed.accounts[0].id },
    "Reopened SQLite contains both purchases and their matching cash debits")
  try expect(saved.securities.count == 2 && saved.securities[0].prices.contains {
    $0.date == "2025-07-01" && $0.value == "125.25"
  } && (try store.history().count) == 1, "New title, quotes and transactions share one undo step")

  let exported = try exportPortfolioXML(saved)
  let restored = try parsePortfolioXML(exported)
  try expect(exported.contains("<!--inline comment-->") && exported.contains("<!--price history-->")
    && restored.transactions.count == saved.transactions.count
    && purchases.allSatisfy { purchase in
      guard let match = restored.transactions.first(where: { $0.id == purchase.id }),
        let peer = purchases.first(where: {
          $0.id != purchase.id && $0.crossEntryId == purchase.crossEntryId
        }),
        let matchCrossEntry = match.crossEntryId
      else { return false }
      return match.securityId == purchase.securityId && amount(match.amount) == amount(purchase.amount)
        && restored.transactions.contains { $0.id == peer.id && $0.crossEntryId == matchCrossEntry }
    }, "XML preflight and export preserve links, amounts and legacy metadata")

  model.undo()
  try expect(try store.snapshot().document == seed, "One undo restores holdings, cash and quotes")
  model.redo()
  try expect(try store.snapshot().document == saved, "One redo restores the whole position import")

  let repeated = preview()
  try expect(repeated.possibleDuplicatePurchaseIds.count == 2
    && !model.commitPositionCSV(repeated, expectedRevision: model.documentRevision, expectedIdentity: identity),
    "Reading the same list flags both purchases and cannot silently repeat them")
  try expect(try store.snapshot().document == saved && store.history().count == 1,
    "An excluded repeat leaves SQLite and history unchanged")

  let mixedReplay = preview(csv.replacingOccurrences(of: "125,25", with: "125,26")
    + "\n2025-07-03;Synthetische Beispielaktie;EUR;52,50;1;Neuer Kauf;2025-07-03;52,50")
  try expect(mixedReplay.errors.isEmpty && mixedReplay.possibleDuplicatePurchaseIds.count == 2
    && model.commitPositionCSV(mixedReplay, expectedRevision: model.documentRevision, expectedIdentity: identity),
    "A mixed repeat still imports its new purchase")
  let replayed = try store.snapshot().document
  let newLegs = replayed.transactions.filter { $0.note == "Neuer Kauf" }
  try expect(newLegs.count == 2 && Set(newLegs.map(\.ownerType)) == ["account", "portfolio"]
    && replayed.transactions.count == saved.transactions.count + 2
    && replayed.securities[0].prices.contains { $0.date == "2025-07-01" && $0.value == "125.25" }
    && replayed.securities[0].prices.contains { $0.date == "2025-07-03" && $0.value == "52.5" },
    "Only the new pair and its quote reach SQLite; the omitted duplicate quote stays untouched")
  model.undo()
  try expect(try store.snapshot().document == saved, "Undo restores the exact pre-review state")

  let explicit = preview()
  guard let selected = explicit.transactions.first(where: {
    $0.ownerType == "portfolio" && explicit.possibleDuplicatePurchaseIds.contains($0.id)
  }) else { throw CheckFailure(description: "Explicit duplicate review has no purchase to select") }
  try expect(model.commitPositionCSV(explicit, includingDuplicates: [selected.id],
    expectedRevision: model.documentRevision, expectedIdentity: identity),
    "Explicitly selecting one possible duplicate allows that buy")
  let explicitSaved = try store.snapshot().document
  try expect(explicitSaved.transactions.count == saved.transactions.count + 2
    && explicitSaved.transactions.filter { $0.crossEntryId == selected.crossEntryId }.count == 2,
    "Explicit selection keeps both legs and leaves the other purchase excluded")
  model.undo()

  let stale = preview()
  let staleRevision = model.documentRevision
  let otherConnection = try PortfolioStore.openExisting(store.url)
  var external = saved
  external.accounts[0].name = "Extern geändert"
  try otherConnection.save(external, name: "Extern geändert", expectedRevision: staleRevision)
  try expect(stale.errors.isEmpty
    && !model.commitPositionCSV(stale, includingDuplicates: stale.possibleDuplicatePurchaseIds,
      expectedRevision: staleRevision, expectedIdentity: identity)
    && (try store.snapshot().document) == external && (try store.history().count) == 2,
    "SQLite revision guard rejects the review after a concurrent write")

  var unsupported = seed
  unsupported.version = 69
  let incompatibleStore = try PortfolioStore.createNew(folder.appendingPathComponent("unsupported.sqlite"))
  try incompatibleStore.save(unsupported, name: "XML-Grenzfall", recordHistory: false)
  let incompatibleModel = AppModel(store: incompatibleStore)
  let incompatible = parsePositionCSV(csv, document: incompatibleModel.document,
    account: seed.accounts[0], portfolio: seed.portfolios[0], mapping: mapping)
  try expect(incompatible.errors.isEmpty
    && !incompatibleModel.commitPositionCSV(incompatible,
      expectedRevision: incompatibleModel.documentRevision, expectedIdentity: incompatibleModel.documentIdentity),
    "An unexportable version is caught before committing a valid preview")
  try expect(try incompatibleStore.snapshot().document == unsupported && incompatibleStore.history().isEmpty,
    "Failed XML preflight leaves both the original document and history in place")
  return count
}

struct AppModelPositionCSVChecksScenario: ViewCheckSuite {
  static let name = "session.appmodelpositioncsvchecks"
  static func run() throws { count += try runAppModelPositionCSVChecks() }
}
