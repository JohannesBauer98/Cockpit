import AppContracts
@testable import CockpitApp
import Foundation
import PortfolioCore
import PortfolioIO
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

@MainActor private func runRealEstateImportProtectionChecks() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-estate-import-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("portfolio.sqlite"))
  let input = folder.appendingPathComponent("replacement.xml")
  let imported = PortfolioDocument(accounts: [Account(id: "cash", name: "Imported account", currency: "EUR")])
  try exportPortfolioXML(imported).write(to: input, atomically: true, encoding: .utf8)
  let model = AppModel(store: store)
  let session = model.documentSession
  let emptyRequest = try await session.prepareXMLImportInBackground(input)
  try require(!emptyRequest.replacesData, "An empty database accepts the first PP XML import without replacement confirmation")

  let estate = [RealEstateProperty(name: "Synthetic property", debtFree: true)]
  let saved = await session.updateDocumentInBackground("Add real estate") { $0.realEstate = estate }
  try require(saved, "The property-only database can be saved")
  let request = try await session.prepareXMLImportInBackground(input)
  try require(request.replacesData, "A database with only real estate requires PP XML replacement confirmation")
  var prompted = false
  session.confirmXMLReplacement = { _, _ in
    prompted = true
    return false
  }
  await session.importXMLInBackground(input, expected: request.expected)
  let stored = try store.snapshot()
  try require(prompted && stored.info.revision == request.expected.revision && stored.document.realEstate == estate,
    "Cancelling replacement preserves the property records in SQLite")
}

@MainActor private func runBackgroundWriterChecks() async throws -> Int {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-writer-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let original = folder.appendingPathComponent("portfolio.sqlite")
  let archived = folder.appendingPathComponent("archived.sqlite")
  let store = try PortfolioStore.createNew(original)
  let model = AppModel(store: store)
  let session = model.documentSession
  var checks = 0
  func expect(_ result: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try result() else { throw CheckFailure(description: message) }
    checks += 1
  }

  let first = await session.updateDocumentInBackground("Add an account") {
    $0.accounts.append(Account(id: "account", name: "Opening name", currency: "EUR"))
  }
  try expect(first, "The first background save commits to the portfolio")
  try expect(model.updateDocument("Rename the account") { $0.accounts[0].name = "Intervening name" },
    "The existing store can commit between background saves")
  let second = await session.updateDocumentInBackground("Rename the account again") { $0.accounts[0].name = "Latest name" }
  let savedName = try store.snapshot().document.accounts.first?.name
  try expect(second && savedName == "Latest name",
    "The background writer uses the latest tip after an intervening write through another connection")

  await session.moveHistoryInBackground(redo: false)
  try expect(model.document.accounts.first?.name == "Intervening name", "Background undo restores the right revision")
  await session.moveHistoryInBackground(redo: true)
  try expect(model.document.accounts.first?.name == "Latest name", "Background redo restores the newest revision")

  let substitute = folder.appendingPathComponent("substitute.sqlite")
  do {
    let replacement = try PortfolioStore.createNew(substitute)
    let initialRevision = try replacement.info().revision
    for revision in initialRevision..<session.documentRevision {
      let account = Account(id: "replacement", name: "Replacement \(revision)", currency: "EUR")
      try replacement.save(PortfolioDocument(accounts: [account]), name: "Replacement")
    }
    try expect(try replacement.info().revision == session.documentRevision, "The replacement has the same revision number")
  }
  try FileManager.default.moveItem(at: original, to: archived)
  try FileManager.default.moveItem(at: substitute, to: original)
  let stale = await session.updateDocumentInBackground("Edit the replaced file") { $0.accounts[0].name = "Stale edit" }
  let archivedAccount = try PortfolioStore.openExisting(archived).snapshot().document.accounts.first
  let replacementAccount = try PortfolioStore.openExisting(original).snapshot().document.accounts.first
  try expect(!stale && archivedAccount?.name == "Latest name" && replacementAccount?.id == "replacement",
    "The reused connection refuses to modify either file after the original path is replaced")

  await session.openDatabase(original)
  let reopened = await session.updateDocumentInBackground("Rename the replacement account") { $0.accounts[0].name = "Reopened" }
  let reopenedAccount = try PortfolioStore.openExisting(original).snapshot().document.accounts.first
  try expect(reopened && reopenedAccount?.name == "Reopened",
    "Opening the replacement establishes a new writer connection")
  session.closeDatabase()
  return checks
}

@MainActor private func runBackgroundBackupRevisionCheck() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-backup-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let source = folder.appendingPathComponent("portfolio.sqlite")
  let destination = folder.appendingPathComponent("backup.sqlite")
  let store = try PortfolioStore.createNew(source)
  let model = AppModel(store: store)
  let captured = try store.snapshot()
  guard let request = model.prepareBackup?() else {
    throw CheckFailure(description: "The active portfolio should offer a backup.")
  }
  try await request.writeInBackground(to: destination)
  let backupBefore = try Data(contentsOf: destination)
  let original = try PortfolioStore.readBackup(destination)
  try require(original.document == captured.document && original.name == captured.info.name,
    "The background backup contains the captured document and name")

  let expected = DocumentStamp(model)
  let other = try PortfolioStore.openExisting(source)
  var changed = original.document
  changed.accounts.append(Account(id: "cash", name: "Cash", currency: "EUR"))
  try other.save(changed, name: "Updated elsewhere", expectedRevision: expected.revision)
  try require(DocumentStamp(model) == expected, "The session still holds the captured revision")
  do {
    try await request.writeInBackground(to: destination)
    throw CheckFailure(description: "The backup accepted a stale revision from another SQLite connection.")
  } catch StoreError.conflict {
    let unchangedBackup = try Data(contentsOf: destination)
    try require(unchangedBackup == backupBefore, "A stale backup request preserves the destination file")
  }

  try require(model.reload(), "Reload accepts the newer revision")
  guard let retry = model.prepareBackup?() else {
    throw CheckFailure(description: "The reloaded portfolio should offer a new backup.")
  }
  try await retry.writeInBackground(to: destination)
  let updated = try PortfolioStore.readBackup(destination)
  try require(updated.document == changed && updated.name == "Updated elsewhere",
    "A new background backup request exports the updated revision")
}

@MainActor private func runLinkedPortfolioChecks() async throws -> Int {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-linked-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let cloud = folder.appendingPathComponent("Library/Mobile Documents", isDirectory: true)
  let source = cloud.appendingPathComponent("Cloud example.sqlite")
  let estate = [RealEstateProperty(name: "Synthetic linked property", debtFree: true)]
  try PortfolioStore.createNew(source).save(PortfolioDocument(realEstate: estate), name: "Linked example", recordHistory: false)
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
  let openingRevision = session.documentRevision
  let localSaved = await session.updateDocumentInBackground("Save in linked workspace") { $0.accounts.append(local) }
  try expect(localSaved, "Save in the linked workspace")
  let renamed = await session.updateDocumentInBackground("Rename linked account") { $0.accounts[0].name = "New local name" }
  try expect(renamed, "A local save can follow a pending linked write: \(model.error ?? "no error")")
  try await waitForStatus("Saved to linked file")
  try expect(try savedIDs() == ["local"], "A save replaces the selected file with a complete SQLite snapshot")
  try expect(try PortfolioStore.readBackup(source).document.accounts.first?.name == "New local name"
    && session.portfolioWritePhase == nil, "The last local revision reaches the linked file and clears its progress status")
  try expect(try PortfolioStore.readBackup(source).document.realEstate == estate,
    "Publishing account changes preserves the real estate records in the linked file")

  // Inspect a copy so opening the store cannot modify the linked file.
  let publishedCopy = folder.appendingPathComponent("published.sqlite")
  try FileManager.default.copyItem(at: source, to: publishedCopy)
  let published = try PortfolioStore.openExisting(publishedCopy)
  let snapshot = try published.snapshot()
  try expect(snapshot.info.revision == openingRevision + 2 && snapshot.info.revision == session.documentRevision
    && snapshot.document == session.document, "The linked snapshot contains both committed edits at the current revision")
  try published.undo(expectedRevision: snapshot.info.revision)
  try expect(try published.read().accounts.first?.name == "Local", "The published snapshot can undo the second edit")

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
    try store.save(PortfolioDocument(accounts: [remote], realEstate: estate), name: "Remote")
  }
  let conflict = Account(id: "conflict", name: "Conflicting local edit", currency: "EUR")
  let conflictSaved = await session.updateDocumentInBackground("Save conflicting local edit") { $0.accounts.append(conflict) }
  try expect(conflictSaved, "The edit is durably saved in the workspace")
  try await waitForStatus("Changes kept on this device")
  try expect(try savedIDs() == ["remote"], "A newer source version is never overwritten")
  guard let backup = session.prepareBackup() else { throw CheckFailure(description: "No backup request available") }
  let backupFile = folder.appendingPathComponent("local-backup.sqlite")
  try await backup.writeInBackground(to: backupFile)
  try expect(try Set(PortfolioStore.readBackup(backupFile).document.accounts.map(\.id)) == ["local", "conflict"],
    "A background backup captures the live working revision after a linked publication conflict")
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
    try await runRealEstateImportProtectionChecks()
    count += try await runBackgroundWriterChecks()
    try await runBackgroundBackupRevisionCheck()
    count += try await runLinkedPortfolioChecks()
  }
}
