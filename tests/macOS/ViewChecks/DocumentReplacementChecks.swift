import AppContracts
@testable import AppSession
@testable import CockpitApp
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence
import ReferenceCases

private enum ExpectedPortfolioCopyCancellation: Error { case cancelled }

private final class PortfolioCopyCancellationCheck: @unchecked Sendable {
  private let lock = NSLock()
  private var checks = 0

  func check() throws {
    lock.lock()
    checks += 1
    let shouldCancel = checks == 3
    lock.unlock()
    if shouldCancel { throw ExpectedPortfolioCopyCancellation.cancelled }
  }
}

private func runPortfolioFileCopyChecks() throws {
  let files = FileManager.default
  let folder = files.temporaryDirectory.appendingPathComponent("cockpit-file-copy-" + UUID().uuidString)
  defer { try? files.removeItem(at: folder) }
  try files.createDirectory(at: folder, withIntermediateDirectories: true)

  let source = folder.appendingPathComponent("source.sqlite")
  let copied = folder.appendingPathComponent("copied.sqlite")
  try Data("abc".utf8).write(to: source)
  let fingerprint = try PortfolioFileCopy.copyForTesting(from: source, to: copied, byteLimit: 3)
  try require(try Data(contentsOf: copied) == Data("abc".utf8)
    && fingerprint == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    "A portfolio at the physical limit is copied completely and fingerprinted in the same pass")

  let oversized = folder.appendingPathComponent("oversized.sqlite")
  let oversizedDestination = folder.appendingPathComponent("oversized-copy.sqlite")
  _ = files.createFile(atPath: oversized.path, contents: nil)
  let sparse = try FileHandle(forWritingTo: oversized)
  try sparse.truncate(atOffset: UInt64(PortfolioFileCopy.maximumBytes + 1))
  try sparse.close()
  do {
    try PortfolioFileCopy.copy(from: oversized, to: oversizedDestination)
    throw CheckFailure(description: "An oversized portfolio passed the physical-size preflight.")
  } catch PortfolioFileCopyError.tooLarge {
    try require(!files.fileExists(atPath: oversizedDestination.path),
      "An oversized regular file is rejected before a destination is retained")
  }

  let streamedDestination = folder.appendingPathComponent("streamed-copy.sqlite")
  do {
    try PortfolioFileCopy.copyForTesting(
      from: URL(fileURLWithPath: "/dev/zero"), to: streamedDestination, byteLimit: 3)
    throw CheckFailure(description: "A stream with undersized metadata bypassed the byte counter.")
  } catch PortfolioFileCopyError.tooLarge {
    try require(!files.fileExists(atPath: streamedDestination.path),
      "The streaming counter rejects limit-plus-one bytes even when source metadata reports no size")
  }

  let cancelledDestination = folder.appendingPathComponent("cancelled-copy.sqlite")
  let cancellation = PortfolioCopyCancellationCheck()
  do {
    try PortfolioFileCopy.copyForTesting(from: URL(fileURLWithPath: "/dev/zero"), to: cancelledDestination,
      byteLimit: 2 * 1_024 * 1_024, checkCancellation: cancellation.check)
    throw CheckFailure(description: "A cancelled portfolio copy continued.")
  } catch ExpectedPortfolioCopyCancellation.cancelled {
    try require(!files.fileExists(atPath: cancelledDestination.path),
      "Cancellation after the first chunk removes the interrupted destination")
  }
}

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

@MainActor private func runXMLReplacementDecisionChecks() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-xml-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("Sandbox.sqlite"))
  let model = AppModel(store: store)
  let session = model.documentSession
  let input = ReferenceCase.resolve("reference/synthetic.xml")
  let sample = try session.prepareXMLImport(input).document
  let rates = [ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: "1.03")]
  // Isolate each field in memory, even when a valid ledger would also require related records.
  let cases: [(String, PortfolioDocument)] = [
    ("watchlist", .init(watchlists: [.init(id: "list", name: "Ideas")])),
    ("dashboard", .init(dashboards: [.init(id: "dashboard", name: "Returns")])),
    ("taxonomy", .init(taxonomies: [.init(id: "tax", name: "Regions", root: .init(id: "root", name: "All"))])),
    ("chart", .init(chartProfiles: [.init(id: "chart", set: .assets, name: "Assets", seriesWire: "")])),
    ("plan", .init(plans: [.init(id: "plan", name: "Savings", start: "2025-01-01", amount: "20")])),
    ("group", .init(portfolioGroups: [.init(id: "group", name: "Family", portfolioIds: [], accountIds: [])])),
    ("property", .init(properties: ["setting": "value"])),
    ("attribute", .init(securityAttributeDefinitions: [
      .init(id: "text-field", name: "Notes", kind: "java.lang.String", target: "name.abuchen.portfolio.model.Security")
    ])),
    ("currency", .init(baseCurrency: "USD")),
    ("source", .init(rawXml: "<client/>")),
    ("security", .init(securities: sample.securities)),
    ("account", .init(accounts: sample.accounts)),
    ("portfolio", .init(portfolios: sample.portfolios)),
    ("transaction", .init(transactions: sample.transactions)),
    ("real estate", .init(realEstate: [.init(name: "House", debtFree: true)]))
  ]
  for (field, document) in cases {
    session.document = document
    let sync = try session.prepareXMLImport(input)
    let background = try await session.prepareXMLImportInBackground(input)
    try require(sync.replacesData && background.replacesData, "Either path must protect a standalone \(field)")
  }

  let metadata = PortfolioDocument(version: 69, warnings: ["Synthetic warning"], exchangeRates: rates,
    properties: [:], securityAttributeDefinitions: [], portfolioGroups: [], portfolioGroupsMetadataVersion: 1,
    transactionMetadataVersion: 1, chartProfiles: [], chartProfilesMetadataVersion: 1, realEstate: [])
  for document in [PortfolioDocument(), metadata] {
    session.document = document
    let sync = try session.prepareXMLImport(input)
    let background = try await session.prepareXMLImportInBackground(input)
    try require(!sync.replacesData && !background.replacesData, "Empty collections and metadata need no review")
    try require(sync.document.exchangeRates == document.exchangeRates
      && background.document.exchangeRates == document.exchangeRates, "Both paths retain rates")
  }
  try store.save(PortfolioDocument(exchangeRates: rates), name: "Sandbox")
  try require(model.reload(), "Load the named rates-only portfolio with history")
  var prompted = false
  session.confirmXMLReplacement = { _, _ in prompted = true; return false }
  session.importXML(input)
  let saved = try store.snapshot()
  try require(!prompted && saved.document.exchangeRates == rates && saved.document.transactions.count == 9,
    "The first import applies directly and preserves exchange rates")
}

@MainActor private func runWatchlistXMLReplacementChecks() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-ideas-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("Sandbox.sqlite"))
  let ideas = PortfolioDocument(watchlists: [.init(id: "ideas", name: "Ideas")])
  try store.save(ideas, name: "Sandbox")
  try store.save(PortfolioDocument(), name: "Temporary")
  try store.undo()
  let model = AppModel(store: store)
  let session = model.documentSession
  let input = ReferenceCase.resolve("reference/synthetic.xml")
  let stamp = DocumentStamp(session)
  let history = try store.history().map(\.id)
  func expectUnchanged() throws {
    let reopened = try PortfolioStore.openExisting(store.url)
    let snapshot = try reopened.snapshot()
    let persistedHistory = try reopened.history().map(\.id)
    let canRedo = try reopened.canRedo()
    try require(session.activeDatabaseURL == store.url && DocumentStamp(session) == stamp
      && session.projectName == "Sandbox" && session.document == ideas
      && session.history.map(\.id) == history && session.redoAvailable, "Review preserves the active portfolio")
    try require(snapshot.info.revision == stamp.revision && snapshot.info.name == "Sandbox"
      && snapshot.document == ideas && persistedHistory == history && canRedo, "Review leaves SQLite untouched")
  }

  var prompts = 0
  session.confirmXMLReplacement = { _, _ in
    prompts += 1
    return false
  }
  let request = try await session.prepareXMLImportInBackground(input)
  try require(request.replacesData && request.document.securities.count == 1
    && request.document.transactions.count == 9, "Review the public sample before replacing Ideas")
  try expectUnchanged()
  session.importXML(input)
  try expectUnchanged()
  await session.importXMLInBackground(input, expected: stamp)
  try expectUnchanged()
  try require(prompts == 2, "Cancel and retry ask both times")

  session.confirmXMLReplacement = { _, _ in prompts += 1; return true }
  await session.importXMLInBackground(input, expected: stamp)
  let replayed = await session.applyXMLImportInBackground(request)
  let reopened = try PortfolioStore.openExisting(store.url)
  let saved = try reopened.snapshot()
  let savedHistory = try reopened.history()
  let canRedo = try reopened.canRedo()
  try require(prompts == 3 && !replayed && session.documentIdentity != stamp.identity
    && saved.info.revision == stamp.revision + 1 && session.documentRevision == saved.info.revision
    && saved.info.name == "synthetic" && saved.document == request.document && session.document == saved.document
    && savedHistory.count == history.count + 1 && !canRedo, "Confirmation commits once and rejects replay")
  await session.moveHistoryInBackground(redo: false)
  let undone = try reopened.snapshot()
  try require(undone.document == ideas && undone.info.name == "Sandbox" && session.document == ideas
    && session.projectName == "Sandbox" && session.redoAvailable, "One Undo restores Sandbox and Ideas")

  let stale = try session.prepareXMLImport(input)
  try require(session.updateDocument("Rename") { $0.watchlists[0].name = "Edited" }, "Save an intervening edit")
  try require(!session.applyXMLImport(stale), "A stale request cannot replace the edit")
  let edited = try store.snapshot()
  try require(edited.document.watchlists.first?.name == "Edited" && edited.info.revision == stale.expected.revision + 1,
    "Only the intervening edit was written")
  let conflict = try session.prepareXMLImport(input)
  let externalRevision = try reopened.save(ideas, name: "External")
  let applied = await session.applyXMLImportInBackground(conflict)
  let external = try store.snapshot()
  try require(!applied && external.info.revision == externalRevision && external.info.name == "External"
    && external.document == ideas, "SQLite refuses to overwrite an external revision")
  let other = try PortfolioStore.createNew(folder.appendingPathComponent("Other.sqlite"))
  await session.openDatabase(other.url)
  let switched = try other.snapshot()
  try require(session.activeDatabaseURL == other.url && !session.applyXMLImport(conflict),
    "Switching documents invalidates the preview")
  let after = try other.snapshot()
  try require(after.info.revision == switched.info.revision && after.document == switched.document,
    "A request from another file leaves the new file untouched")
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
    try runPortfolioFileCopyChecks()
    count += try runDocumentReplacementChecks()
    try await runXMLReplacementDecisionChecks()
    try await runWatchlistXMLReplacementChecks()
    try await runRealEstateImportProtectionChecks()
    count += try await runBackgroundWriterChecks()
    try await runBackgroundBackupRevisionCheck()
    count += try await runLinkedPortfolioChecks()
  }
}
