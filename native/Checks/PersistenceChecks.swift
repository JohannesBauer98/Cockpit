import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

func runPersistenceChecks() throws -> Int {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "vermoegen-check-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = try PortfolioStore(url: directory.appendingPathComponent("portfolio.sqlite"))
  var document = PortfolioDocument(
    accounts: [Account(id: "a", name: "Cash", currency: "EUR")],
    portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")])
  document.securities = [Security(id: "s", name: "Test", currency: "EUR")]
  let trade = Transaction(
    id: "t", ownerType: "portfolio", ownerId: "p", type: "BUY", date: "2026-01-02",
    amount: "9007199254740993.25", currency: "EUR", shares: "1.12345678", securityId: "s",
    units: [TransactionUnit(type: "FEE", amount: "1", currency: "EUR")])
  try LedgerCommands.upsert(trade, in: &document)
  try require(document.transactions.count == 2, "Kauf erzeugt zwei Buchungen")
  try require(
    document.transactions.first(where: { $0.ownerType == "account" })?.shares == "0",
    "Gegenbuchung besitzt keine Stücke")
  try require(
    document.transactions.first(where: { $0.ownerType == "account" })?.units.isEmpty == true,
    "Gebühren werden nur einmal verbucht")
  let before = try store.info().revision
  try store.save(document, name: "Test", description: "Kauf", expectedRevision: before)
  let restored = try store.read()
  try require(restored == document, "SQLite speichert Dezimalstrings ohne Präzisionsverlust")
  var staleRejected = false
  do {
    try store.save(PortfolioDocument(), name: "Wrong", expectedRevision: before)
  } catch StoreError.conflict { staleRejected = true }
  try require(staleRejected, "Veraltete Revision wird abgewiesen")
  let after = try store.read()
  try require(after == document, "Abgewiesene Revision verändert keine Daten")
  let backup = directory.appendingPathComponent("backup.sqlite")
  try store.backup(to: backup)
  let copy = try PortfolioStore(url: backup)
  let copyDocument = try copy.read()
  try require(copyDocument == document, "Online-Sicherung ist vollständig wiederherstellbar")
  let backupContents = try PortfolioStore.readBackup(backup)
  try require(
    backupContents.document == document && backupContents.name == "Test",
    "Sicherung wird schreibgeschützt geöffnet und geprüft")
  try store.undo()
  let undone = try store.read()
  let history = try store.history()
  try require(
    undone.transactions.isEmpty && history.isEmpty, "Rückgängig stellt atomar den alten Stand her")
  LedgerCommands.deleteTransaction("t", in: &document)
  try require(document.transactions.isEmpty, "Löschen entfernt beide Gegenposten")
  document.accounts.append(Account(id: "usd", name: "USD", currency: "USD"))
  let transfer = Transaction(
    id: "fx", ownerType: "account", ownerId: "a", type: "TRANSFER_OUT", date: "2026-01-02",
    amount: "100", currency: "EUR", shares: "0")
  try LedgerCommands.upsert(transfer, in: &document, targetOwnerId: "usd", targetAmount: "110")
  try require(
    document.transactions.first(where: { $0.id == "fx" })?.units.first?.exchangeRate
      == "0.9090909091", "Fremdwährungsübertrag enthält korrekte Kursrichtung")
  var modified = document.transactions.first(where: { $0.id == "fx" })!
  modified.amount = "120"
  try LedgerCommands.upsert(modified, in: &document, targetAmount: "132")
  try require(
    document.transactions.first(where: { $0.type == "TRANSFER_IN" })?.amount == "132",
    "Fremdwährungs-Zielbetrag wird mitgeändert")
  try require(
    document.transactions.first(where: { $0.id == "fx" })?.units.first?.forexAmount == "132",
    "Bearbeitung aktualisiert auch die gespeicherte FX-Einheit")
  modified = document.transactions.first(where: { $0.id == "fx" })!
  modified.units.append(TransactionUnit(type: "FEE", amount: "2.50", currency: "EUR"))
  modified.note = "Notiz geändert"
  try LedgerCommands.upsert(modified, in: &document)
  try require(
    document.transactions.first(where: { $0.id == "fx" })?.units == modified.units,
    "Notizänderung erhält sämtliche Gebühren und Umrechnungseinheiten")
  modified.amount = "150"
  try LedgerCommands.upsert(modified, in: &document, targetAmount: "165")
  try require(
    document.transactions.first(where: { $0.id == "fx" })?.units.contains {
      $0.type == "FEE" && $0.amount == "2.50"
    } == true,
    "Betragsänderung am Fremdwährungsübertrag erhält Gebühren")
  let valid = document
  var invalid = document.transactions.first(where: { $0.id == "fx" })!
  invalid.date = "2026-01-02garbage"
  var rejected = false
  do { try LedgerCommands.upsert(invalid, in: &document) } catch { rejected = true }
  try require(rejected && document == valid, "Ungültiges Datum wird ohne Teiländerung abgewiesen")
  for rate in ["0", "-1", "1oops"] {
    var broken = valid
    let index = broken.transactions.firstIndex { $0.id == "fx" }!
    broken.transactions[index].units[0].exchangeRate = rate
    rejected = false
    do { try LedgerCommands.validate(broken) } catch { rejected = true }
    try require(rejected, "Ungültiger FX-Kurs wird abgewiesen")
  }
  var missing = valid
  let missingIndex = missing.transactions.firstIndex { $0.id == "fx" }!
  missing.transactions[missingIndex].units[0].forexCurrency = nil
  rejected = false
  do { try LedgerCommands.validate(missing) } catch { rejected = true }
  try require(rejected, "Unvollständige FX-Einheiten werden abgewiesen")
  let snapshot = try store.snapshot()
  try require(
    snapshot.document.transactions.isEmpty && snapshot.info.revision == before + 2,
    "Dokument und Revision werden als konsistenter Snapshot gelesen")
  let second = try PortfolioStore(url: directory.appendingPathComponent("portfolio.sqlite"))
  try second.save(valid, name: "Andere Instanz", expectedRevision: snapshot.info.revision)
  rejected = false
  do { try store.undo(expectedRevision: snapshot.info.revision) } catch StoreError.conflict {
    rejected = true
  }
  try require(
    rejected && (try store.read()) == valid, "Rückgängig überschreibt keine fremde neue Revision")
  if let path = ProcessInfo.processInfo.environment["PP_EXAMPLE_FILE"] {
    let imported = try parsePortfolioXML(String(contentsOfFile: path, encoding: .utf8))
    try LedgerCommands.validate(imported)
    return 23
  }
  return 22
}
