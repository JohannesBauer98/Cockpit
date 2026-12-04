@testable import CockpitApp
import Combine
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelPortfolioLifecycleChecks() async throws -> Int {
  var checks = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    checks += 1
  }

  let files = FileManager.default
  let root = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
  let fixturePath = ["COCKPIT_EXAMPLE_XML", "VERMOEGEN_EXAMPLE_XML"]
    .compactMap { ProcessInfo.processInfo.environment[$0] }
    .first { !$0.isEmpty } ?? "src/reference/fixtures/synthetic.xml"
  let fixture = fixturePath.hasPrefix("/")
    ? URL(fileURLWithPath: fixturePath) : root.appendingPathComponent(fixturePath)
  guard files.isReadableFile(atPath: fixture.path) else {
    throw CheckFailure(
      description: "Example XML is missing at \(fixturePath).")
  }
  let example = try parsePortfolioXML(String(contentsOf: fixture, encoding: .utf8))
  guard let account = example.accounts.first(where: { $0.retired != true }) else {
    throw CheckFailure(description: "The example XML lacks an active account for the portfolio-switch check.")
  }

  let id = "cockpit-portfolio-check-\(UUID().uuidString)"
  let testDirectory = root.appendingPathComponent(".local/\(id)", isDirectory: true)
  let appSupport = testDirectory.appendingPathComponent("Application Support", isDirectory: true)
  let custom = testDirectory.appendingPathComponent("Eigene Vermögen", isDirectory: true)
  let a = appSupport.appendingPathComponent("portfolio.sqlite")
  let b = custom.appendingPathComponent("Vermögen B.sqlite")
  let firstRunDomain = "\(id).first-run"
  let upgradeDomain = "\(id).upgrade"
  let missingDomain = "\(id).missing"
  guard let firstRunDefaults = UserDefaults(suiteName: firstRunDomain),
    let upgradeDefaults = UserDefaults(suiteName: upgradeDomain),
    let missingDefaults = UserDefaults(suiteName: missingDomain)
  else { throw CheckFailure(description: "Could not create isolated preferences.") }
  defer {
    firstRunDefaults.removePersistentDomain(forName: firstRunDomain)
    upgradeDefaults.removePersistentDomain(forName: upgradeDomain)
    missingDefaults.removePersistentDomain(forName: missingDomain)
    try? files.removeItem(at: testDirectory)
  }

  func deposit(_ id: String, amount: String) -> PortfolioCore.Transaction {
    PortfolioCore.Transaction(
      id: id, ownerType: "account", ownerId: account.id, type: "DEPOSIT", date: "2025-01-03",
      amount: amount, currency: account.currency, shares: "0")
  }
  let bookingA = deposit("\(id)-a", amount: "31.25")
  let bookingB = deposit("\(id)-b", amount: "42.50")
  let bookingCopy = deposit("\(id)-copy", amount: "13.75")

  let firstRun = AppModel(dataDirectory: appSupport, catalogDefaults: firstRunDefaults)
  try expect(!firstRun.databaseReady && firstRun.activeDatabaseURL == nil
    && firstRun.recentPortfolios.isEmpty && !files.fileExists(atPath: a.path),
    "First launch shows an empty file picker and leaves the default database uncreated")
  for (url, name) in [(a, "Vermögen A"), (b, "Vermögen B")] {
    await firstRun.createDatabase(url)
    try expect(firstRun.databaseReady && firstRun.activeDatabaseURL == url
      && firstRun.document.transactions.isEmpty,
      "New portfolio opens the selected empty SQLite file")
    try expect(firstRun.commitReplacement(example, name: name, description: "Testimport",
      expected: DocumentStamp(firstRun)), "Beispiel-XML in isolierter SQLite-Datei speichern")
    firstRun.closeDatabase()
    try expect(!firstRun.databaseReady && firstRun.activeDatabaseURL == nil
      && firstRun.document.transactions.isEmpty && firstRun.history.isEmpty && !firstRun.redoAvailable,
      "Closing clears the document, history, and redo state")
  }

  upgradeDefaults.set(b.path, forKey: "lastDatabasePath")
  let beforeUpgrade = try [Data(contentsOf: a), Data(contentsOf: b)]
  let model = AppModel(dataDirectory: appSupport, catalogDefaults: upgradeDefaults)
  try expect(try !model.databaseReady && model.activeDatabaseURL == nil
    && Set(model.recentPortfolios.map(\.url)) == Set([a, b])
    && model.recentPortfolios.allSatisfy(\.isAvailable)
    && [Data(contentsOf: a), Data(contentsOf: b)] == beforeUpgrade,
    "Migration remembers the last path and default file without opening or modifying either")

  let missing = custom.appendingPathComponent("Nicht erreichbar.sqlite")
  missingDefaults.set(missing.path, forKey: "lastDatabasePath")
  let missingUpgrade = AppModel(dataDirectory: appSupport, catalogDefaults: missingDefaults)
  try expect(!missingUpgrade.databaseReady
    && missingUpgrade.recentPortfolios.contains { $0.url == missing && !$0.isAvailable }
    && !files.fileExists(atPath: missing.path),
    "A missing legacy entry stays discoverable without creating a replacement file")

  var openStates: [Bool] = []
  let opening = model.documentSession.$isOpeningDatabase.sink { openStates.append($0) }
  await model.openDatabase(a)
  try expect(openStates == [false, true, false] && !model.isOpeningDatabase,
    "A successful background open publishes and clears the loading state")
  try expect(model.databaseReady && model.projectName == "Vermögen A"
    && model.recentPortfolios.first?.url == a && model.recentPortfolios.first?.name == "Vermögen A"
    && model.recentPortfolios.first?.lastOpenedAt != nil,
    "Opening a file loads its saved name and updates the recent order")
  try expect(model.saveTransaction(bookingA), "Buchung A speichern")
  let stampA = DocumentStamp(model)
  let alias = custom.appendingPathComponent("Alias A.sqlite")
  try files.createSymbolicLink(at: alias, withDestinationURL: a)
  await model.openDatabase(alias)
  try expect(DocumentStamp(model) == stampA && model.recentPortfolios.count == 2,
    "An alias to the active file leaves the current project and catalog unchanged")

  await model.openDatabase(b)
  try expect(model.activeDatabaseURL == b && model.projectName == "Vermögen B"
    && !model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "Switching to B leaves A's transactions in A")
  try expect(model.saveTransaction(bookingB), "Buchung B speichern")
  let stampB = DocumentStamp(model)
  try expect(stampB.revision == stampA.revision && stampB.identity != stampA.identity
    && !model.commitReplacement(example, name: "Entwurf A", description: "Veralteter Entwurf",
      expected: stampA)
    && DocumentStamp(model) == stampB && model.projectName == "Vermögen B",
    "A draft from A cannot overwrite B at the same revision")

  let unrelated = custom.appendingPathComponent("Fremde Datei.sqlite")
  let unrelatedContents = Data("keine Cockpit-Datei".utf8)
  try unrelatedContents.write(to: unrelated)
  for invalidURL in [missing, unrelated] {
    model.error = nil
    openStates.removeAll()
    await model.openDatabase(invalidURL)
    try expect(openStates == [true, false] && !model.isOpeningDatabase
      && model.error != nil && model.databaseReady && model.activeDatabaseURL == b
      && DocumentStamp(model) == stampB && model.recentPortfolios.count == 2,
      "A failed switch clears the loading state and preserves the active file, revision, and catalog")
  }

  let existingPortfolio = try Data(contentsOf: a)
  let recentBeforeCreate = model.recentPortfolios.map(\.id)
  openStates.removeAll()
  await model.createDatabase(a)
  try expect(openStates == [true, false] && !model.isOpeningDatabase && !model.isSavingPortfolio
    && model.error != nil && model.activeDatabaseURL == b && DocumentStamp(model) == stampB
    && model.recentPortfolios.map(\.id) == recentBeforeCreate,
    "A failed background creation clears progress and preserves the active portfolio and recent list")
  try expect(try Data(contentsOf: a) == existingPortfolio,
    "Creating a portfolio at an occupied path leaves the existing file intact")
  opening.cancel()
  try expect(try Data(contentsOf: unrelated) == unrelatedContents
    && !files.fileExists(atPath: missing.path),
    "A failed open leaves databases unchanged")

  await model.openDatabase(a)
  try expect(model.activeDatabaseURL == a && model.documentRevision == stampA.revision
    && model.document.transactions.contains(where: { $0.id == bookingA.id })
    && !model.document.transactions.contains(where: { $0.id == bookingB.id }),
    "Switching A to B and back restores A's changes, revision, and history")
  model.undo()
  try expect(model.redoAvailable && !model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "Undo affects the reopened file A alone")
  model.redo()
  try expect(model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "Redo restores the change in A")

  let backup = custom.appendingPathComponent("Sicherung.sqlite")
  let copiedBackup = appSupport.appendingPathComponent("Geteilte Kopie.sqlite")
  do {
    let active = try PortfolioStore.openExisting(a)
    try active.backup(to: backup)
  }
  try files.copyItem(at: backup, to: copiedBackup)
  await model.openDatabase(copiedBackup)
  try expect(model.activeDatabaseURL == copiedBackup
    && model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "The standalone backup contains the last saved revision")
  try expect(model.saveTransaction(bookingCopy), "Die geteilte Kopie kann separat bearbeitet werden")
  await model.openDatabase(a)
  try expect(!model.document.transactions.contains(where: { $0.id == bookingCopy.id }),
    "Editing the shared copy leaves the original intact")
  model.closeDatabase()

  let moved = custom.appendingPathComponent("Vermögen B umgezogen.sqlite")
  try files.moveItem(at: b, to: moved)
  let restarted = AppModel(dataDirectory: appSupport, catalogDefaults: upgradeDefaults)
  guard let oldB = restarted.recentPortfolios.first(where: { $0.url == b }) else {
    throw CheckFailure(description: "The previous path is missing from the picker after restart.")
  }
  try expect(!restarted.databaseReady && !oldB.isAvailable,
    "Restart shows the picker and marks the moved entry")
  await restarted.openDatabase(unrelated, replacing: oldB)
  try expect(restarted.error != nil && restarted.recentPortfolios.contains(where: { $0.url == b }),
    "An invalid replacement leaves the missing entry unchanged")
  await restarted.openDatabase(moved, replacing: oldB)
  try expect(restarted.activeDatabaseURL == moved && restarted.recentPortfolios.first?.url == moved
    && !restarted.recentPortfolios.contains(where: { $0.url == b })
    && restarted.document.transactions.contains(where: { $0.id == bookingB.id })
    && restarted.documentRevision == stampB.revision,
    "Locating the moved file updates its path and preserves B's transaction and revision")
  restarted.closeDatabase()

  guard let oldA = restarted.recentPortfolios.first(where: { $0.url == a }) else {
    throw CheckFailure(description: "The default file is missing before removing the entry.")
  }
  restarted.removeRecentPortfolio(oldA)
  let afterRemoval = AppModel(dataDirectory: appSupport, catalogDefaults: upgradeDefaults)
  try expect(files.fileExists(atPath: a.path) && !afterRemoval.recentPortfolios.contains { $0.url == a }
    && afterRemoval.recentPortfolios.contains { $0.url == moved },
    "Removal deletes the catalog entry and migration keeps it removed after restart")
  return checks
}

struct AppModelPortfolioLifecycleChecksScenario: ViewCheckSuite {
  static let name = "session.appmodelportfoliolifecyclechecks"
  static func run() async throws { count += try await runAppModelPortfolioLifecycleChecks() }
}
