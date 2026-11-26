import AppContracts
@testable import CockpitApp
import Foundation
import PortfolioCore
import PortfolioPersistence

@MainActor func runDocumentReplacementChecks() throws -> Int {
  var count = 0
  func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try value() else { throw CheckFailure(description: message) }; count += 1
  }
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-replacement-" + UUID().uuidString)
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

@MainActor private func runLinkedPortfolioChecks() async throws -> Int {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-linked-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let cloud = folder.appendingPathComponent("Library/Mobile Documents", isDirectory: true)
  let source = cloud.appendingPathComponent("Cloud example.sqlite")
  _ = try PortfolioStore.createNew(source)
  let directory = folder.appendingPathComponent("AppData")
  let workspaces = directory.appendingPathComponent("LinkedPortfolios")
  let abandoned = workspaces.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: abandoned, withIntermediateDirectories: true)
  try Data().write(to: abandoned.appendingPathComponent("lease"))
  let model = AppModel(dataDirectory: directory, catalogDefaults: nil)
  let session = model.documentSession
  var checks = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    checks += 1
  }
  func waitForStatus(_ english: String) async throws {
    for _ in 0..<250 {
      if session.linkedFileStatus == L10n.text(english) { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw CheckFailure(description: "Linked file did not reach status: " + english + " " + (model.error ?? ""))
  }
  func savedIDs() throws -> [String] {
    try PortfolioStore.readBackup(source).document.accounts.map(\.id)
  }

  try expect(!FileManager.default.fileExists(atPath: abandoned.path), "An abandoned synced workspace is removed")
  await model.openDatabase(source)
  try await waitForStatus("Linked file")
  let concurrent = AppModel(dataDirectory: directory, catalogDefaults: nil)
  try expect(try !FileManager.default.contentsOfDirectory(atPath: workspaces.path).isEmpty
    && concurrent.documentSession.recentPortfolios.count == 1, "Another session leaves the open workspace intact")
  try expect(session.activeDatabaseURL?.resolvingSymlinksInPath() == source.resolvingSymlinksInPath()
    && session.recentPortfolios.first?.linkedBookmark != nil, "The selected file is the linked document")
  let local = Account(id: "local", name: "Local", currency: "EUR")
  let localSaved = await session.updateDocumentInBackground("Save in linked workspace") { $0.accounts.append(local) }
  try expect(localSaved, "Save in the linked workspace")
  let renamed = await session.updateDocumentInBackground("Rename linked account") { $0.accounts[0].name = "New local name" }
  try expect(renamed, "A local save can follow a pending linked write")
  try await waitForStatus("Saved to linked file")
  try expect(try savedIDs() == ["local"], "A save replaces the selected file with a complete SQLite snapshot")
  try expect(try PortfolioStore.readBackup(source).document.accounts.first?.name == "New local name"
    && session.portfolioWritePhase == nil, "The last local revision reaches the linked file and clears its progress status")

  await session.moveHistoryInBackground(redo: false)
  try await waitForStatus("Saved to linked file")
  try expect(try PortfolioStore.readBackup(source).document.accounts.first?.name == "Local",
    "Undo restores the previous linked revision")
  await session.moveHistoryInBackground(redo: false)
  try await waitForStatus("Saved to linked file")
  try expect(try savedIDs().isEmpty, "Undo is also written to the linked file")
  await session.moveHistoryInBackground(redo: true)
  try await waitForStatus("Saved to linked file")
  try expect(try savedIDs() == ["local"], "Redo is also written to the linked file")

  let remote = Account(id: "remote", name: "Remote", currency: "EUR")
  do {
    let store = try PortfolioStore.openExisting(source)
    try store.save(PortfolioDocument(accounts: [remote]), name: "Remote")
  }
  let conflict = Account(id: "conflict", name: "Conflicting local edit", currency: "EUR")
  let conflictSaved = await session.updateDocumentInBackground("Save conflicting local edit") { $0.accounts.append(conflict) }
  try expect(conflictSaved, "The edit is durably saved in the workspace")
  try await waitForStatus("Changes kept on this device")
  try expect(try savedIDs() == ["remote"], "A newer source version is never overwritten")
  let recovery = session.recentPortfolios.first { $0.linkedBookmark == nil }
  let recoveredIDs = try recovery.map { try PortfolioStore.readBackup($0.url).document.accounts.map(\.id) } ?? []
  let contents = FileManager.default.subpaths(atPath: directory.path) ?? []
  try expect(Set(recoveredIDs) == ["local", "conflict"],
    "Conflicting edits are available as a separate recovery file (found: \(recoveredIDs), recents: \(session.recentPortfolios.map(\.name)), files: \(contents))")

  session.closeDatabase()
  let relaunched = AppModel(dataDirectory: directory, catalogDefaults: nil)
  try expect(relaunched.documentSession.recentPortfolios.contains { $0.url == recovery?.url },
    "Recovery survives closing and relaunching the app")
  guard let linked = relaunched.documentSession.recentPortfolios.first(where: { $0.linkedBookmark != nil }) else {
    throw CheckFailure(description: "The saved link was lost")
  }
  try await relaunched.documentSession.openLinkedDatabase(linked.url, bookmark: linked.linkedBookmark, replacing: linked)
  try expect(relaunched.document.accounts.map(\.id) == ["remote"], "Reopening the link reads the latest source version")
  relaunched.closeDatabase()
  return checks
}

struct DocumentReplacementChecksScenario: ViewCheckSuite {
  static let name = "session.documentreplacementchecks"
  static func run() async throws {
    count += try runDocumentReplacementChecks()
    count += try await runLinkedPortfolioChecks()
  }
}
