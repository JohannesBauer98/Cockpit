import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@MainActor func runAppModelPortfolioLifecycleChecks() throws -> Int {
  var checks = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    checks += 1
  }

  let files = FileManager.default
  let root = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
  let fixturePath = ProcessInfo.processInfo.environment["VERMOEGEN_EXAMPLE_XML"]
    .flatMap { $0.isEmpty ? nil : $0 } ?? ".local/fixtures/Vermoegen_Example.xml"
  let fixture = fixturePath.hasPrefix("/")
    ? URL(fileURLWithPath: fixturePath) : root.appendingPathComponent(fixturePath)
  guard files.isReadableFile(atPath: fixture.path) else {
    throw CheckFailure(
      description: "Beispiel-XML fehlt. Führe python3 tools/prepare-example.py aus oder setze VERMOEGEN_EXAMPLE_XML.")
  }
  let example = try parsePortfolioXML(String(contentsOf: fixture, encoding: .utf8))
  guard let account = example.accounts.first(where: { $0.retired != true }) else {
    throw CheckFailure(description: "Die Beispiel-XML enthält kein aktives Konto für die Wechselprüfung.")
  }

  let id = "vermoegen-portfolio-check-\(UUID().uuidString)"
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
  else { throw CheckFailure(description: "Isolierte Einstellungen konnten nicht angelegt werden.") }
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
    "Erststart zeigt die leere Dateiauswahl und legt keine Standarddatenbank an")
  for (url, name) in [(a, "Vermögen A"), (b, "Vermögen B")] {
    firstRun.createDatabase(url)
    try expect(firstRun.databaseReady && firstRun.activeDatabaseURL == url
      && firstRun.document.transactions.isEmpty,
      "Die Neuanlage öffnet genau die gewählte leere SQLite-Datei")
    try expect(firstRun.commitReplacement(example, name: name, description: "Testimport",
      expected: DocumentStamp(firstRun)), "Beispiel-XML in isolierter SQLite-Datei speichern")
    firstRun.closeDatabase()
    try expect(!firstRun.databaseReady && firstRun.activeDatabaseURL == nil
      && firstRun.document.transactions.isEmpty && firstRun.history.isEmpty && !firstRun.redoAvailable,
      "Schließen leert Dokument, Verlauf und Wiederholen im Modell")
  }

  upgradeDefaults.set(b.path, forKey: "lastDatabasePath")
  let beforeUpgrade = try [Data(contentsOf: a), Data(contentsOf: b)]
  let model = AppModel(dataDirectory: appSupport, catalogDefaults: upgradeDefaults)
  try expect(try !model.databaseReady && model.activeDatabaseURL == nil
    && Set(model.recentPortfolios.map(\.url)) == Set([a, b])
    && model.recentPortfolios.allSatisfy(\.isAvailable)
    && [Data(contentsOf: a), Data(contentsOf: b)] == beforeUpgrade,
    "Der Umstieg merkt den letzten Pfad und die Standarddatei, ohne die Dateien zu öffnen oder zu ändern")

  let missing = custom.appendingPathComponent("Nicht erreichbar.sqlite")
  missingDefaults.set(missing.path, forKey: "lastDatabasePath")
  let missingUpgrade = AppModel(dataDirectory: appSupport, catalogDefaults: missingDefaults)
  try expect(!missingUpgrade.databaseReady
    && missingUpgrade.recentPortfolios.contains { $0.url == missing && !$0.isAvailable }
    && !files.fileExists(atPath: missing.path),
    "Ein fehlender Alteintrag bleibt auffindbar und erzeugt keine leere Ersatzdatei")

  model.openDatabase(a)
  try expect(model.databaseReady && model.projectName == "Vermögen A"
    && model.recentPortfolios.first?.url == a && model.recentPortfolios.first?.name == "Vermögen A"
    && model.recentPortfolios.first?.lastOpenedAt != nil,
    "Erfolgreiches Öffnen übernimmt den gespeicherten Namen und aktualisiert die Reihenfolge")
  try expect(model.saveTransaction(bookingA), "Buchung A speichern")
  let stampA = DocumentStamp(model)
  let alias = custom.appendingPathComponent("Alias A.sqlite")
  try files.createSymbolicLink(at: alias, withDestinationURL: a)
  model.openDatabase(alias)
  try expect(DocumentStamp(model) == stampA && model.recentPortfolios.count == 2,
    "Ein Alias zur aktiven Datei löst keinen Projektwechsel und keinen weiteren Eintrag aus")

  model.openDatabase(b)
  try expect(model.activeDatabaseURL == b && model.projectName == "Vermögen B"
    && !model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "Buchungen aus A erscheinen beim Wechsel nicht in B")
  try expect(model.saveTransaction(bookingB), "Buchung B speichern")
  let stampB = DocumentStamp(model)
  try expect(stampB.revision == stampA.revision && stampB.identity != stampA.identity
    && !model.commitReplacement(example, name: "Entwurf A", description: "Veralteter Entwurf",
      expected: stampA)
    && DocumentStamp(model) == stampB && model.projectName == "Vermögen B",
    "Ein Entwurf aus A kann B auch bei derselben Revision nicht überschreiben")

  let unrelated = custom.appendingPathComponent("Fremde Datei.sqlite")
  let unrelatedContents = Data("keine Vermögen-Datei".utf8)
  try unrelatedContents.write(to: unrelated)
  for invalidURL in [missing, unrelated] {
    model.error = nil
    model.openDatabase(invalidURL)
    try expect(model.error != nil && model.databaseReady && model.activeDatabaseURL == b
      && DocumentStamp(model) == stampB && model.recentPortfolios.count == 2,
      "Ein fehlgeschlagener Wechsel erhält aktive Datei, Revision und Katalog")
  }
  try expect(try Data(contentsOf: unrelated) == unrelatedContents
    && !files.fileExists(atPath: missing.path),
    "Fehlgeschlagenes Öffnen ersetzt oder erzeugt keine Datenbank")

  model.openDatabase(a)
  try expect(model.activeDatabaseURL == a && model.documentRevision == stampA.revision
    && model.document.transactions.contains(where: { $0.id == bookingA.id })
    && !model.document.transactions.contains(where: { $0.id == bookingB.id }),
    "Nach A → B → A sind Änderungen, Revision und Historie von A wieder da")
  model.undo()
  try expect(model.redoAvailable && !model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "Rückgängig wirkt nur auf die erneut geöffnete Datei A")
  model.redo()
  try expect(model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "Wiederholen stellt die Änderung in A wieder her")

  let backup = custom.appendingPathComponent("Sicherung.sqlite")
  let copiedBackup = appSupport.appendingPathComponent("Geteilte Kopie.sqlite")
  do {
    let active = try PortfolioStore.openExisting(a)
    try active.backup(to: backup)
  }
  try files.copyItem(at: backup, to: copiedBackup)
  model.openDatabase(copiedBackup)
  try expect(model.activeDatabaseURL == copiedBackup
    && model.document.transactions.contains(where: { $0.id == bookingA.id }),
    "Die einzeln kopierte Sicherungsdatei enthält den zuletzt gespeicherten Stand")
  try expect(model.saveTransaction(bookingCopy), "Die geteilte Kopie kann separat bearbeitet werden")
  model.openDatabase(a)
  try expect(!model.document.transactions.contains(where: { $0.id == bookingCopy.id }),
    "Eine Bearbeitung der geteilten Kopie verändert das Original nicht")
  model.closeDatabase()

  let moved = custom.appendingPathComponent("Vermögen B umgezogen.sqlite")
  try files.moveItem(at: b, to: moved)
  let restarted = AppModel(dataDirectory: appSupport, catalogDefaults: upgradeDefaults)
  guard let oldB = restarted.recentPortfolios.first(where: { $0.url == b }) else {
    throw CheckFailure(description: "Der alte Pfad fehlt nach dem Neustart in der Auswahl.")
  }
  try expect(!restarted.databaseReady && !oldB.isAvailable,
    "Neustart zeigt die Auswahl und markiert einen verschobenen Eintrag")
  restarted.openDatabase(unrelated, replacing: oldB)
  try expect(restarted.error != nil && restarted.recentPortfolios.contains(where: { $0.url == b }),
    "Eine ungeeignete Ersatzdatei ändert den fehlenden Eintrag nicht")
  restarted.openDatabase(moved, replacing: oldB)
  try expect(restarted.activeDatabaseURL == moved && restarted.recentPortfolios.first?.url == moved
    && !restarted.recentPortfolios.contains(where: { $0.url == b })
    && restarted.document.transactions.contains(where: { $0.id == bookingB.id })
    && restarted.documentRevision == stampB.revision,
    "Erfolgreiches Wiederfinden ersetzt den alten Pfad und erhält Buchung und Revision von B")
  restarted.closeDatabase()

  guard let oldA = restarted.recentPortfolios.first(where: { $0.url == a }) else {
    throw CheckFailure(description: "Die Standarddatei fehlt vor dem Entfernen des Eintrags.")
  }
  restarted.removeRecentPortfolio(oldA)
  let afterRemoval = AppModel(dataDirectory: appSupport, catalogDefaults: upgradeDefaults)
  try expect(files.fileExists(atPath: a.path) && !afterRemoval.recentPortfolios.contains { $0.url == a }
    && afterRemoval.recentPortfolios.contains { $0.url == moved },
    "Entfernen löscht nur den Eintrag und der Umstieg fügt ihn beim Neustart nicht erneut hinzu")
  return checks
}
