import ReferenceCases
@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelSecurityCSVChecks() throws -> Int {
  var count = 0
  func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try value() else { throw CheckFailure(description: message) }
    count += 1
  }
  func encoded(_ document: PortfolioDocument) throws -> Data {
    let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
    return try encoder.encode(document)
  }
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vermoegen-security-csv-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("attributes.sqlite"))
  let seed = try parsePortfolioXML(String(contentsOf: ReferenceCase(id: "xml/security-attributes").file("input/security-attributes"), encoding: .utf8))
  try store.save(seed, name: "Wertpapier-CSV-Prüfung", description: "Öffentlich synthetisch", recordHistory: false)
  let model = AppModel(store: store)
  let initial = try encoded(model.document)
  let identity = model.documentIdentity, revision = model.documentRevision
  let session = SecurityCSVImportSession(document: model.document, identity: identity, revision: revision)
  try expect(session.isCurrent(identity: identity, revision: revision, databaseReady: true), "CSV file session binds actual project and revision")
  try expect(!session.isCurrent(identity: UUID(), revision: revision, databaseReady: true)
    && !session.isCurrent(identity: identity, revision: revision + 1, databaseReady: true)
    && !session.isCurrent(identity: identity, revision: revision, databaseReady: false), "CSV file session rejects switched, edited or unavailable project")
  let header = "Wertpapiername;ISIN;Währung;Notiz;Kursdatum;Kurs;Wiedervorlage;Kurslimit"
  let row = "Synthetische Beispielaktie;;EUR;CSV-Notiz;2025-08-03;155,25;2025-08-02;>= 150,25"
  let created = "Neuer Titel;US0000000099;USD;Neu;2025-08-03;12,5;;"
  let preview = parseSecurityCSV(header + "\n" + row + "\n" + created, document: model.document)
  try expect(preview.errors.isEmpty && preview.created.count == 1 && preview.updates.count == 1, "CSV has one reviewed update plus one new security")
  try expect(!model.commitSecurityCSV(preview, expectedRevision: revision, expectedIdentity: UUID()), "CSV cannot commit to a different project with the same revision")
  try expect(!model.commitSecurityCSV(preview, expectedRevision: revision + 1, expectedIdentity: identity), "CSV stale revision is rejected")
  let mixed = parseSecurityCSV(header + "\n" + row + "\n" + created + "\nUngültig;;XYZ;;;;;", document: model.document)
  try expect(!mixed.errors.isEmpty && !model.commitSecurityCSV(mixed, expectedRevision: revision, expectedIdentity: identity), "Mixed valid and invalid master data does not partially commit")
  var duplicate = preview; duplicate.created.append(preview.created[0])
  try expect(!model.commitSecurityCSV(duplicate, expectedRevision: revision, expectedIdentity: identity), "Duplicate new security IDs reject the whole change")
  var repeatUpdate = preview; repeatUpdate.updates.append(preview.updates[0])
  try expect(!model.commitSecurityCSV(repeatUpdate, expectedRevision: revision, expectedIdentity: identity), "Duplicate before/after updates are rejected")
  try expect(try encoded(store.snapshot().document) == initial && store.history().isEmpty, "All rejected previews leave SQLite and history unchanged")
  try expect(model.commitSecurityCSV(preview, expectedRevision: revision, expectedIdentity: identity), "Master-data changes commit atomically")
  let committed = try store.snapshot().document
  try expect(committed.transactions == seed.transactions && committed.accounts == seed.accounts && committed.portfolios == seed.portfolios,
    "Master data import preserves holdings and cash bookings")
  try expect(committed.securities.count == seed.securities.count + 1 && (try store.history().count) == 1, "Both new and changed security use one history entry")
  let exported = try exportPortfolioXML(committed)
  let restored = try parsePortfolioXML(exported)
  let updated = restored.securities.first { $0.id == seed.securities[0].id }
  try expect(updated?.note == "CSV-Notiz" && updated?.feed == seed.securities[0].feed
    && updated?.typedAttributes?["date-field"]?.date == "2025-08-02"
    && updated?.typedAttributes?["limit-field"]?.limit == "150.25"
    && updated?.prices.contains { $0.date == "2025-08-03" && $0.value == "155.25" } == true
    && exported.contains("Unbekannter Typ bleibt erhalten"), "Updated values, original feed and unknown XML survive export")
  try expect(try encoded(PortfolioStore.openExisting(store.url).snapshot().document) == encoded(committed), "Independent SQLite reopen contains complete master-data import")
  model.undo()
  try expect(try encoded(store.snapshot().document) == initial, "One undo restores all original master data")
  model.redo()
  try expect(try encoded(store.snapshot().document) == encoded(committed), "One redo restores new and updated security")
  try expect(!model.commitSecurityCSV(preview, expectedRevision: model.documentRevision, expectedIdentity: identity), "Even with current revision an outdated before snapshot is rejected")
  let unchanged = parseSecurityCSV(header + "\n" + row + "\n" + created, document: model.document)
  try expect(unchanged.errors.isEmpty && unchanged.created.isEmpty && unchanged.updates.isEmpty
    && !model.commitSecurityCSV(unchanged, expectedRevision: model.documentRevision, expectedIdentity: identity), "Repeated equivalent CSV creates no additional history")

  let triviaStore = try PortfolioStore.createNew(folder.appendingPathComponent("trivia.sqlite"))
  let trivia = try parsePortfolioXML(String(contentsOf: ReferenceCase(id: "xml/xml-trivia").file("input/xml-trivia"), encoding: .utf8))
  try triviaStore.save(trivia, name: "Kommentarprüfung", description: "Öffentlich synthetisch", recordHistory: false)
  let triviaModel = AppModel(store: triviaStore)
  let unsafe = parseSecurityCSV("Wertpapiername;Notiz\nSynthetische Beispielaktie;Neue Notiz", document: triviaModel.document)
  try expect(unsafe.errors.isEmpty && unsafe.updates.count == 1, "Comment-bearing note change is reviewable before XML preflight")
  try expect(!triviaModel.commitSecurityCSV(unsafe, expectedRevision: triviaModel.documentRevision, expectedIdentity: triviaModel.documentIdentity), "XML preflight refuses a lossy inline-comment rewrite before SQLite")
  try expect(try encoded(triviaStore.snapshot().document) == encoded(triviaModel.document)
    && encoded(triviaModel.document) == encoded(trivia) && triviaStore.history().isEmpty, "Failed XML preflight preserves exact document and history")
  return count
}

struct AppModelSecurityCSVChecksScenario: ViewCheckSuite {
  static let name = "session.appmodelsecuritycsvchecks"
  static func run() throws { count += try runAppModelSecurityCSVChecks() }
}
