import ReferenceCases
@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelTypedGroupChecks() throws -> Int {
  var count = 0
  func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try value() else { throw CheckFailure(description: message) }
    count += 1
  }

  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
    "vermoegen-typed-group-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("groups.sqlite"))
  let xml = try String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8)
  var seed = try parsePortfolioXML(xml)
  let shared = seed.accounts[0].id
  let nativeDepot = Portfolio(id: shared, name: "Natives Testdepot", referenceAccountId: shared)
  seed.portfolios.append(nativeDepot)
  try store.save(seed, name: "Gruppenprüfung", recordHistory: false)
  let model = AppModel(store: store)
  let group = PortfolioGroup(
    id: "group", name: "Getrennte Anteile", portfolioIds: [shared], accountIds: [shared],
    accountWeights: [shared: 2500], portfolioWeights: [shared: 7500])
  try expect(model.updateDocument("Gruppe gespeichert") { $0.portfolioGroups = [group] },
    "Native group edit works in a document imported from PP XML")
  let reopened = try PortfolioStore.openExisting(store.url).snapshot().document
  try expect(reopened.portfolioGroups == [group], "SQLite preserves both weights across reopen")
  let backup = folder.appendingPathComponent("backup.sqlite")
  try store.backup(to: backup)
  try expect(try PortfolioStore.readBackup(backup).document.portfolioGroups == [group],
    "A standalone SQLite backup preserves both typed group weights")
  let attemptedExport = Result { try exportPortfolioXML(reopened) }
  if case .failure = attemptedExport {
    count += 1
  } else {
    throw CheckFailure(description: "PP XML export must reject a group with unrepresentable owner identities")
  }

  let preview = parsePositionCSV(
    "Datum;Wertpapiername;Wert;Stück\n2025-07-01;Synthetische Beispielaktie;52,50;1",
    document: model.document, account: seed.accounts[0], portfolio: nativeDepot,
    mapping: .init(decimalSeparator: ","))
  let committed = model.commitPositionCSV(
    preview, expectedRevision: model.documentRevision, expectedIdentity: model.documentIdentity)
  try expect(preview.errors.isEmpty && committed,
    "The native group does not block preflight for unrelated purchases: \(model.error ?? "unbekannt")")
  try expect(try store.snapshot().document.portfolioGroups == [group],
    "An unrelated import leaves native group weights untouched")
  model.undo()
  try expect(try store.snapshot().document == reopened,
    "Undo restores the state with both group weights and the original transactions")
  return count
}

struct AppModelTypedGroupChecksScenario: ViewCheckSuite {
  static let name = "session.appmodeltypedgroupchecks"
  static func run() throws { count += try runAppModelTypedGroupChecks() }
}
