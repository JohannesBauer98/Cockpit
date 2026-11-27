import CSQLite
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

func runPersistenceChecks() throws -> Int {
  let codecChecks = try runDocumentCodecChecks()
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "cockpit-check-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: directory) }
  let newURL = directory.appendingPathComponent("new.sqlite")
  let newStore = try PortfolioStore.createNew(newURL)
  try newStore.save(PortfolioDocument(), name: "Eigenes Vermögen")
  var createRejected = false
  do { _ = try PortfolioStore.createNew(newURL) } catch { createRejected = true }
  try require(
    createRejected && (try newStore.info()).name == "Eigenes Vermögen",
    "Neues Portfolio überschreibt auch bei gleichem Dateinamen keine vorhandene Datei")
  let openedStore = try PortfolioStore.openExisting(newURL)
  try require(
    try openedStore.info().name == "Eigenes Vermögen",
    "Öffnen erhält den gespeicherten Projektnamen")
  let unrelatedURL = directory.appendingPathComponent("unrelated.sqlite")
  let unrelated = Data("Eine ganz andere Datei".utf8)
  try unrelated.write(to: unrelatedURL)
  var openRejected = false
  do { _ = try PortfolioStore.openExisting(unrelatedURL) } catch { openRejected = true }
  try require(
    openRejected && (try Data(contentsOf: unrelatedURL)) == unrelated,
    "Öffnen einer fremden Datei wird ohne Initialisierung oder Veränderung abgewiesen")
  let missingURL = directory.appendingPathComponent("missing.sqlite")
  openRejected = false
  do { _ = try PortfolioStore.openExisting(missingURL) } catch { openRejected = true }
  try require(
    openRejected && !FileManager.default.fileExists(atPath: missingURL.path),
    "Ein fehlendes zuletzt geöffnetes Portfolio wird nicht stillschweigend leer neu angelegt")
  let closedURL = directory.appendingPathComponent("closed.sqlite")
  var closed: PortfolioStore? = try PortfolioStore.createNew(closedURL)
  try closed?.save(PortfolioDocument(), name: "Geschlossen")
  closed = nil
  let reopenedClosed = try PortfolioStore.openExisting(closedURL)
  try require(
    try reopenedClosed.info().name == "Geschlossen",
    "Ein vollständig geschlossenes Portfolio lässt sich erneut validieren und öffnen")
  let planAccount = Account(id: "plan-account", name: "Savings", currency: "EUR")
  let plan = InvestmentPlan(id: "monthly", name: "Monthly deposit", accountId: planAccount.id,
    autoGenerate: true, start: "2026-01-31", amount: "42", type: "DEPOSIT")
  var advanced = PortfolioDocument(accounts: [planAccount], plans: [plan])
  let months = try planMonthChoices(plan, in: advanced, through: "2026-03-31")
  try require(months.map(\.id) == ["2026-01", "2026-02", "2026-03"] &&
    months.map(\.scheduledDate) == ["2026-02-02", "2026-03-02", "2026-03-31"],
    "Weekend adjustments retain the nominal month")
  guard let march = months.last else { throw CheckFailure(description: "The March plan month is missing") }
  try bookPlanMonth(march, planId: plan.id, bookingDate: "2026-01-20", in: &advanced) { "manual-march" }
  try require(advanced.transactions.count == 1 && advanced.transactions[0].date == "2026-01-20T00:00" &&
    advanced.plans[0].manuallyBookedMonths == ["manual-march": "2026-03"],
    "One transaction uses the selected booking date and remains linked to March")
  try reopenedClosed.save(advanced, name: "Geschlossen")
  var reloadedPlan = try PortfolioStore.openExisting(closedURL).read()
  try require(reloadedPlan.plans[0].manuallyBookedMonths == advanced.plans[0].manuallyBookedMonths,
    "The stored plan retains its booked months when reopened")
  var retried = reloadedPlan
  var duplicateMonthRejected = false
  do {
    try bookPlanMonth(march, planId: plan.id, bookingDate: "2026-01-20", in: &retried) { "duplicate-march" }
  } catch { duplicateMonthRejected = true }
  try require(duplicateMonthRejected && retried == reloadedPlan, "Retrying a booked month has no effect")
  var runNumber = 0
  let catchUp = try generatePlanTransactions(reloadedPlan, planId: plan.id, until: "2026-03-31") {
    runNumber += 1
    return "scheduled-\(runNumber)"
  }
  try require(catchUp.dates == ["2026-02-02", "2026-03-02"],
    "The normal execution keeps earlier months open and skips the manually booked March occurrence")
  reloadedPlan.transactions += catchUp.transactions
  reloadedPlan.plans[0].transactionIds = catchUp.planTransactionIds
  try require(try nextOpenPlanDate(reloadedPlan.plans[0], in: reloadedPlan) == "2026-04-30",
    "March stays booked after the earlier dates have been generated")
  LedgerCommands.deleteTransaction("manual-march", in: &reloadedPlan)
  try require(reloadedPlan.plans[0].manuallyBookedMonths == nil &&
    (try nextOpenPlanDate(reloadedPlan.plans[0], in: reloadedPlan)) == "2026-03-31",
    "Deleting the linked booking reopens its occurrence")
  let closedHeader = try Data(contentsOf: closedURL).prefix(20)
  try require(
    Array(closedHeader.suffix(2)) == [1, 1],
    "Neue Portfolios bleiben nach Schreiben, Schließen und erneutem Öffnen im Rollbackmodus")
  let symlink = directory.appendingPathComponent("symlink.sqlite")
  try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: closedURL)
  try require(
    PortfolioStore.refersToSameFile(symlink, closedURL)
      && !PortfolioStore.refersToSameFile(symlink, newURL)
      && (try PortfolioStore.openExisting(symlink).info()).name == "Geschlossen",
    "Ein symbolischer Link öffnet das ursprüngliche Portfolio")
  let store = try PortfolioStore(url: directory.appendingPathComponent("portfolio.sqlite"))
  let grouped = PortfolioDocument(
    accounts: [Account(id: "group-a", name: "A", currency: "EUR")],
    portfolioGroups: [
      PortfolioGroup(id: "group", name: "Gruppe", portfolioIds: [], accountIds: ["group-a"])
    ])
  try LedgerCommands.validate(grouped)
  var missingGroupMember = grouped
  missingGroupMember.accounts = []
  var groupRejected = false
  do { try LedgerCommands.validate(missingGroupMember) } catch { groupRejected = true }
  try require(groupRejected, "Kontolöschung kann keine verwaiste Kontengruppe hinterlassen")
  var duplicateGroupMember = grouped
  duplicateGroupMember.portfolioGroups?[0].accountIds.append("group-a")
  groupRejected = false
  do { try LedgerCommands.validate(duplicateGroupMember) } catch { groupRejected = true }
  try require(groupRejected, "Eine Gruppe kann dasselbe Konto nicht doppelt bewerten")
  for weights in [["group-a": 0], ["group-a": 10001], ["other": 5000]] {
    var invalid = grouped
    invalid.portfolioGroups?[0].weights = weights
    var rejected = false
    do { try LedgerCommands.validate(invalid) } catch { rejected = true }
    try require(
      rejected, "Gruppengewichte müssen zu Mitgliedern gehören und im unterstützten Bereich liegen")
  }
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
  var unusualTrade = document
  let cashIndex = unusualTrade.transactions.firstIndex { $0.ownerType == "account" }!
  unusualTrade.transactions[cashIndex].shares = "1"
  unusualTrade.transactions[cashIndex].units = [
    TransactionUnit(type: "TAX", amount: "0.25", currency: "EUR")
  ]
  var noteOnly = trade
  noteOnly.note = "Neue Notiz"
  try LedgerCommands.upsert(noteOnly, in: &unusualTrade)
  try require(
    unusualTrade.transactions[cashIndex].shares == "1"
      && unusualTrade.transactions[cashIndex].units.first?.amount == "0.25",
    "Notizbearbeitung löscht keine importierten Stück-/Unit-Felder der Gegenbuchung")
  var fxTrade = document
  let tradeIndex = fxTrade.transactions.firstIndex { $0.id == "t" }!
  fxTrade.transactions[tradeIndex].amount = "101"
  fxTrade.transactions[cashIndex].amount = "101"
  fxTrade.transactions[tradeIndex].units.append(
    TransactionUnit(
      type: "GROSS_VALUE", amount: "100", currency: "EUR",
      forexAmount: "125", forexCurrency: "USD", exchangeRate: "0.8"))
  let beforeFXEdit = fxTrade
  var alteredFX = fxTrade.transactions[tradeIndex]
  alteredFX.amount = "201"
  var fxEditRejected = false
  do { try LedgerCommands.upsert(alteredFX, in: &fxTrade) } catch { fxEditRejected = true }
  try require(
    fxEditRejected && fxTrade == beforeFXEdit,
    "Betragsänderung mit veraltetem Fremdwährungsbrutto wird atomar abgewiesen")
  alteredFX.units[1].amount = "200"
  alteredFX.units[1].forexAmount = "250"
  try LedgerCommands.upsert(alteredFX, in: &fxTrade)
  try require(
    fxTrade.transactions[cashIndex].amount == "201",
    "Explizit angepasste Fremdwährungseinheit erlaubt die konsistente Betragsänderung")
  let beforeCashEdit = fxTrade
  var alteredCash = fxTrade.transactions[cashIndex]
  alteredCash.amount = "301"
  fxEditRejected = false
  do { try LedgerCommands.upsert(alteredCash, in: &fxTrade) } catch { fxEditRejected = true }
  try require(
    fxEditRejected && fxTrade == beforeCashEdit,
    "Edit der Cash-Gegenbuchung kann kein unverändertes FX-Brutto der Depotseite hinterlassen")
  var unchangedGross = fxTrade.transactions[tradeIndex]
  unchangedGross.amount = "202"
  unchangedGross.units[0].amount = "2"
  try LedgerCommands.upsert(unchangedGross, in: &fxTrade)
  try require(
    fxTrade.transactions[tradeIndex].units[1].amount == "200",
    "Gleiche Änderung von Kaufnetto und Gebühren erhält ein weiterhin gültiges Fremdwährungsbrutto")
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
  let backupContents = try PortfolioStore.readBackup(backup)
  try require(
    backupContents.document == document && backupContents.name == "Test",
    "Sicherung wird schreibgeschützt geöffnet und geprüft")
  try checkWALConversion(store: store, directory: directory, document: document)
  let sharedDirectory = directory.appendingPathComponent("Weitergabe")
  try FileManager.default.createDirectory(at: sharedDirectory, withIntermediateDirectories: false)
  let copyURL = sharedDirectory.appendingPathComponent("backup.sqlite")
  try FileManager.default.copyItem(at: backup, to: copyURL)
  let copy = try PortfolioStore.openExisting(copyURL)
  try require(
    try copy.read() == document,
    "Die einzelne Sicherungsdatei enthält alle gespeicherten Änderungen des Originals")
  try copy.save(PortfolioDocument(), name: "Eigenständige Kopie")
  try require(
    try store.read() == document && store.info().name == "Test",
    "Änderungen an der weitergegebenen Kopie erreichen das Original nicht")
  try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: sharedDirectory.path)
  defer {
    try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sharedDirectory.path)
  }
  var folderRejected = false
  do { _ = try PortfolioStore.openExisting(copyURL) } catch StoreError.sqlite(let message) {
    folderRejected = message.contains("Ordner")
  }
  try require(folderRejected, "Öffnen verlangt einen beschreibbaren Ordner für SQLite-Begleitdateien")
  let readOnlyURL = directory.appendingPathComponent("readonly.sqlite")
  try FileManager.default.copyItem(at: backup, to: readOnlyURL)
  try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: readOnlyURL.path)
  var readOnlyRejected = false
  do { _ = try PortfolioStore.openExisting(readOnlyURL) } catch StoreError.sqlite(let message) {
    readOnlyRejected = message.contains("Datei muss lesbar und beschreibbar sein")
  }
  try require(readOnlyRejected, "Eine nur lesbare Sicherung wird nicht als editierbares Vermögen geöffnet")
  let legacyURL = directory.appendingPathComponent("legacy.sqlite")
  try FileManager.default.copyItem(at: backup, to: legacyURL)
  var legacyConnection: OpaquePointer?
  try require(
    sqlite3_open(legacyURL.path, &legacyConnection) == SQLITE_OK, "Ältere Testdatenbank öffnen")
  let legacyStatus = sqlite3_exec(
    legacyConnection, """
      DROP TABLE redo_history; DROP TABLE quote_values; DROP TABLE quote_series;
      DROP TABLE quote_days; DROP TABLE document_fields; DROP TABLE row_states;
      DELETE FROM schema_migrations WHERE version>1;
      UPDATE project SET document=\(try sqlBlob(JSONEncoder().encode(document)));
      UPDATE history SET document=\(try sqlBlob(JSONEncoder().encode(PortfolioDocument())));
      """,
    nil, nil, nil)
  sqlite3_close(legacyConnection)
  try require(legacyStatus == SQLITE_OK, "SQLite-Schema der ersten App-Version vorbereiten")
  let legacy = try PortfolioStore.openExisting(legacyURL)
  try require(
    try legacy.read() == document && legacy.history().first?.description == "Kauf"
      && !legacy.canRedo(),
    "Ältere Vermögen behalten Dokument und Verlauf bei der Migration")
  let foreignDatabase = directory.appendingPathComponent("foreign.sqlite")
  try FileManager.default.copyItem(at: backup, to: foreignDatabase)
  var foreignConnection: OpaquePointer?
  try require(
    sqlite3_open(foreignDatabase.path, &foreignConnection) == SQLITE_OK, "Fremde SQLite-Datei vorbereiten")
  let foreignStatus = sqlite3_exec(
    foreignConnection, "DROP TABLE schema_migrations", nil, nil, nil)
  sqlite3_close(foreignConnection)
  try require(foreignStatus == SQLITE_OK, "Fremde Datei ohne Vermögen-Schema erzeugen")
  let foreignBytes = try Data(contentsOf: foreignDatabase)
  var foreignRejected = false
  do { _ = try PortfolioStore.openExisting(foreignDatabase) } catch StoreError.invalidData {
    foreignRejected = true
  }
  try require(
    foreignRejected && (try Data(contentsOf: foreignDatabase)) == foreignBytes,
    "Eine SQLite-Datei ohne Vermögen-Schemamarkierung bleibt beim Öffnen unverändert")
  // A hardlink changes the vnode identity observed by Apple's SQLite VFS.
  // Use an isolated connection and reopen it before checking persisted data.
  let aliasURL = directory.appendingPathComponent("alias-source.sqlite")
  var aliasStore: PortfolioStore? = try PortfolioStore.createNew(aliasURL)
  try aliasStore!.save(document, name: "Alias test")
  let linked = directory.appendingPathComponent("hardlink.sqlite")
  try FileManager.default.linkItem(at: aliasURL, to: linked)
  var sameFileRejected = false
  do { try aliasStore!.backup(to: linked) } catch { sameFileRejected = true }
  try require(
    sameFileRejected && PortfolioStore.refersToSameFile(aliasURL, linked),
    "Ein Hardlink verweist auf dieselbe Datenbank und wird als Sicherungsziel abgewiesen")
  try FileManager.default.removeItem(at: linked)
  aliasStore = nil
  let aliasReopened = try PortfolioStore.openExisting(aliasURL)
  try require(
    try aliasReopened.read() == document,
    "Abgewiesene Hardlink-Sicherung erhält alle Daten nach erneutem Öffnen")
  let futureURL = directory.appendingPathComponent("future.sqlite")
  try store.backup(to: futureURL)
  var futureConnection: OpaquePointer?
  try require(
    sqlite3_open(futureURL.path, &futureConnection) == SQLITE_OK, "Zukünftige Testdatenbank öffnen")
  let futureStatus = sqlite3_exec(
    futureConnection,
    "INSERT INTO schema_migrations VALUES(999,'future')", nil, nil, nil)
  sqlite3_close(futureConnection)
  try require(futureStatus == SQLITE_OK, "Zukünftiges Schema vorbereiten")
  let futureBytes = try Data(contentsOf: futureURL)
  for mode in 0..<3 {
    var rejected = false
    do {
      switch mode {
      case 0: _ = try PortfolioStore.openExisting(futureURL)
      case 1: _ = try PortfolioStore(url: futureURL)
      default: _ = try PortfolioStore.readBackup(futureURL)
      }
    } catch StoreError.newerVersion { rejected = true }
    try require(
      rejected && (try Data(contentsOf: futureURL)) == futureBytes,
      "Eine neuere Datenbankschemaversion bleibt bei Öffnen und Wiederherstellung unverändert")
  }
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
  var feeTransfer = transfer
  feeTransfer.id = "fx-with-fee"
  feeTransfer.units = [TransactionUnit(type: "FEE", amount: "2", currency: "EUR")]
  var withFees = valid
  try LedgerCommands.upsert(feeTransfer, in: &withFees, targetOwnerId: "usd", targetAmount: "110")
  try require(
    withFees.transactions.first(where: { $0.id == "fx-with-fee" })?.units.contains {
      $0.type == "FEE" && $0.amount == "2"
    } == true,
    "Neue Fremdwährungsüberträge erhalten eingegebene Gebühren neben der Umrechnungseinheit")
  var invalidNumber = feeTransfer
  invalidNumber.amount = "١٢٣"
  rejected = false
  do {
    try LedgerCommands.upsert(
      invalidNumber, in: &withFees, targetOwnerId: "usd", targetAmount: "110")
  } catch { rejected = true }
  try require(
    rejected, "Nicht normalisierte Ziffern werden nicht als Dezimalbetrag null interpretiert")
  var invalidStore = valid
  invalidStore.transactions[0].date = "not-a-date"
  let revisionBeforeInvalidSave = try store.info().revision
  rejected = false
  do { try store.save(invalidStore, name: "Invalid") } catch { rejected = true }
  try require(
    rejected && (try store.info().revision) == revisionBeforeInvalidSave
      && (try store.read()) == valid,
    "SQLite erzwingt die Fachinvarianten auch bei direktem API-Zugriff atomar")
  let redoStore = try PortfolioStore(url: directory.appendingPathComponent("redo.sqlite"))
  var counterpartMetadata = valid
  let sourceIndex = counterpartMetadata.transactions.firstIndex { $0.id == "fx" }!
  let targetIndex = counterpartMetadata.transactions.firstIndex { $0.type == "TRANSFER_IN" }!
  counterpartMetadata.transactions[targetIndex].date = "2026-01-03T10:24:15.123456789"
  counterpartMetadata.transactions[targetIndex].note = "Eigene Referenz der Zielbank"
  var changedSource = counterpartMetadata.transactions[sourceIndex]
  changedSource.amount = "160"
  try LedgerCommands.upsert(changedSource, in: &counterpartMetadata, targetAmount: "176")
  try require(
    counterpartMetadata.transactions[targetIndex].date == "2026-01-03T10:24:15.123456789"
      && counterpartMetadata.transactions[targetIndex].note == "Eigene Referenz der Zielbank",
    "Betragsänderung erhält abweichende unveränderte Zeit und Notiz der Gegenbuchung")
  let firstRevision = try redoStore.save(valid, name: "Gespeichert")
  try redoStore.undo(expectedRevision: firstRevision)
  try require(
    try redoStore.canRedo(), "Rückgängig erhält den alten aktuellen Stand zum Wiederholen")
  let reopened = try PortfolioStore(url: directory.appendingPathComponent("redo.sqlite"))
  let undoRevision = try reopened.info().revision
  try reopened.redo(expectedRevision: undoRevision)
  try require(
    (try reopened.read()) == valid && !(try reopened.canRedo()),
    "Wiederholen funktioniert nach erneutem Öffnen der Datenbank")
  try reopened.undo(expectedRevision: try reopened.info().revision)
  try reopened.save(
    PortfolioDocument(), name: "Neuer Zweig", expectedRevision: try reopened.info().revision)
  rejected = false
  do { try reopened.redo() } catch StoreError.noRedo { rejected = true }
  try require(rejected, "Eine neue Änderung nach Rückgängig verwirft den alten Wiederholen-Zweig")
  if let path = ProcessInfo.processInfo.environment["PP_EXAMPLE_FILE"] {
    let imported = try parsePortfolioXML(String(contentsOfFile: path, encoding: .utf8))
    try LedgerCommands.validate(imported)
    return 77 + codecChecks
  }
  return 76 + codecChecks
}

private func checkWALConversion(store: PortfolioStore, directory: URL, document: PortfolioDocument) throws {
  let source = directory.appendingPathComponent("old-wal.sqlite")
  try store.backup(to: source)
  let wal = URL(fileURLWithPath: source.path + "-wal")
  var connection: OpaquePointer?
  let openStatus = sqlite3_open_v2(source.path, &connection, SQLITE_OPEN_READWRITE, nil)
  defer { sqlite3_close(connection) }
  try require(openStatus == SQLITE_OK, "Älteres SQLite-Portfolio für WAL-Umstellung öffnen")
  let update = sqlite3_exec(connection, """
    PRAGMA journal_mode=WAL;
    PRAGMA wal_autocheckpoint=0;
    UPDATE project SET name='Latest change in WAL';
    """, nil, nil, nil)
  try require(update == SQLITE_OK && FileManager.default.fileExists(atPath: wal.path),
    "Ein früherer Cockpit-Stand besitzt eine WAL-Datei mit einer neueren Änderung")

  let beginRead = sqlite3_exec(connection, "BEGIN; SELECT name FROM project;", nil, nil, nil)
  try require(beginRead == SQLITE_OK, "Die ältere Instanz hält einen SQLite-Lesezugriff")
  var busyRejected = false
  do { _ = try PortfolioStore.openExisting(source) } catch StoreError.journalModeUnavailable {
    busyRejected = true
  }
  let endRead = sqlite3_exec(connection, "ROLLBACK;", nil, nil, nil)
  try require(busyRejected && endRead == SQLITE_OK
    && FileManager.default.fileExists(atPath: wal.path),
    "Die Umstellung wartet auf das Schließen der alten Instanz und behält ihre WAL-Datei")

  // The test source is idle and has no other writers. Copy the main file and
  // WAL together so the test candidate starts with a change to recover.
  let candidate = directory.appendingPathComponent("recovered-wal.sqlite")
  try FileManager.default.copyItem(at: source, to: candidate)
  try require(Array(try Data(contentsOf: candidate).prefix(20).suffix(2)) == [2, 2],
    "Die ältere Kopie verwendet vor der Umstellung WAL")
  try FileManager.default.copyItem(at: wal, to: URL(fileURLWithPath: candidate.path + "-wal"))
  var converted: PortfolioStore? = try PortfolioStore.openExisting(candidate)
  try require(
    try converted?.info().name == "Latest change in WAL" && converted?.read() == document,
    "Die Umstellung erhält die neueste WAL-Änderung und das Dokument")
  converted = nil

  let handoff = directory.appendingPathComponent("converted-single-file.sqlite")
  try FileManager.default.copyItem(at: candidate, to: handoff)
  let recovered = try PortfolioStore.readBackup(handoff)
  try require(
    Array(try Data(contentsOf: handoff).prefix(20).suffix(2)) == [1, 1]
      && recovered.name == "Latest change in WAL" && recovered.document == document,
    "Die umgestellte SQLite-Datei enthält auch ohne Begleitdateien den vollständigen Stand")
}

struct PersistenceCheckSuite: CheckSuite {
  static let module: CheckModule = .persistence
  static let name = "persistence.persistence"
  static func run() async throws -> Int { try runPersistenceChecks() }
}
