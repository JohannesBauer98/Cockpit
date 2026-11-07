@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioPersistence

@MainActor func runDocumentReplacementChecks() throws -> Int {
  var count = 0
  func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try value() else { throw CheckFailure(description: message) }; count += 1
  }
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vermoegen-replacement-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("first.sqlite"))
  let model = AppModel(store: store)
  let replacement = PortfolioDocument(accounts: [Account(id: "new", name: "Importkonto", currency: "EUR")])
  let opened = DocumentStamp(model)
  try expect(model.updateDocument("Zwischenzeitliche Änderung") { $0.accounts.append(Account(id: "old", name: "Aktuell", currency: "EUR")) }, "Another action can save while file confirmation is open")
  try expect(!model.commitReplacement(replacement, name: "Import", description: "Import", expected: opened)
    && model.document.accounts.first?.id == "old" && (try store.history().count) == 1,
    "Replacement refuses a changed revision without overwriting the intervening edit")
  let current = DocumentStamp(model)
  try expect(!model.commitReplacement(replacement, name: "Import", description: "Import",
    expected: DocumentStamp(identity: UUID(), revision: current.revision)), "Replacement refuses another project even at matching revision")
  try expect(model.commitReplacement(replacement, name: "Import", description: "Import", expected: current), "Reviewed replacement commits to its original database")
  try expect(model.documentIdentity != current.identity && model.document.accounts == replacement.accounts
    && model.projectName == "Import" && (try store.history().count) == 2, "Replacement changes identity and records exactly one history step")
  model.undo()
  try expect(model.document.accounts.first?.id == "old", "Undo restores the pre-import portfolio")
  model.redo()
  try expect(try PortfolioStore.openExisting(store.url).snapshot().document.accounts == replacement.accounts, "Redo durably restores the replacement")
  let externalStamp = DocumentStamp(model)
  let external = try PortfolioStore.openExisting(store.url)
  let revised = PortfolioDocument(accounts: [Account(id: "external", name: "Anderes Fenster", currency: "EUR")])
  try external.save(revised, name: "Extern", description: "Extern", expectedRevision: externalStamp.revision)
  try expect(!model.commitReplacement(replacement, name: "Veraltet", description: "Veraltet", expected: externalStamp)
    && (try store.snapshot().document.accounts) == revised.accounts,
    "Store optimistic revision still protects changes outside the current AppModel")
  return count
}

struct DocumentReplacementChecksScenario: ViewCheckSuite {
  static let name = "session.documentreplacementchecks"
  static func run() throws { count += try runDocumentReplacementChecks() }
}
