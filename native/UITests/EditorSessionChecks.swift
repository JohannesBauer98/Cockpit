import Foundation
import PortfolioCore
import PortfolioPersistence

@MainActor func runEditorSessionChecks() throws -> Int {
  var count = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    count += 1
  }

  let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("vermoegen-editor-" + UUID().uuidString, isDirectory: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("editor.sqlite"))
  let model = AppModel(store: store)
  let emptyRevision = model.documentRevision
  try expect(
    model.databaseReady && FirstBookingAction(model.document) == .addAccount
      && store.history().isEmpty && model.documentRevision == emptyRevision,
    "Das leere Portfolio bietet die Kontoanlage an, ohne einen Entwurf zu speichern.")

  let opening = EditorSession(document: DocumentStamp(model))
  let account = Account(id: "cash", name: "Verrechnung", currency: "EUR")
  let second = try PortfolioStore.createNew(folder.appendingPathComponent("other.sqlite"))
  let other = AppModel(store: second)
  try expect(
    model.documentRevision == other.documentRevision
      && model.documentIdentity != other.documentIdentity,
    "Die zweite Testdatei hat dieselbe Revision, aber eine andere Projektidentität.")
  try expect(
    !opening.commit(
      in: other,
      {
        other.updateDocument("Konto gespeichert") { $0.accounts.append(account) }
      }) && other.error != nil && second.snapshot().document.accounts.isEmpty
      && second.history().isEmpty,
    "Ein alter Entwurf kann auch bei gleicher Revision nicht in ein anderes Projekt schreiben.")
  try expect(
    opening.commit(
      in: model,
      {
        model.updateDocument("Konto gespeichert") { $0.accounts.append(account) }
      }) && FirstBookingAction(model.document) == .recordDeposit
      && store.snapshot().document.accounts == [account] && store.history().count == 1,
    "Nach explizitem Speichern des ersten Kontos erscheint die Einzahlungsaktion.")

  let depositDefaults = BookingDefaults(model.document, context: BookingContext(type: "DEPOSIT"))
  try expect(
    depositDefaults.ownerType == "account" && depositDefaults.ownerId == account.id
      && depositDefaults.type == "DEPOSIT" && depositDefaults.currency == account.currency,
    "Die erste Einzahlung verwendet die zulässige Buchungsart und das vorhandene Konto.")
  let deposit = Transaction(
    id: "cash-entry", ownerType: "account", ownerId: account.id, type: "DEPOSIT",
    date: "2025-06-03T09:15:23", amount: "75", currency: account.currency, shares: "0")
  try expect(
    EditorSession(document: DocumentStamp(model)).commit(
      in: model,
      {
        model.saveTransaction(deposit)
      }) && FirstBookingAction(model.document) == nil
      && store.snapshot().document.transactions == [deposit],
    "Erst Speichern legt die erste Buchung an und beendet die Einstiegshinweise.")

  let editing = EditorSession(document: DocumentStamp(model))
  try expect(model.deleteTransaction(deposit.id), "Ein zweiter Bedienpfad löscht die Buchung.")
  let deletedRevision = model.documentRevision
  let deletedHistory = try store.history().count
  var edited = deposit
  edited.amount = "80"
  try expect(
    !editing.commit(in: model, { model.saveTransaction(edited) }) && model.error != nil
      && model.documentRevision == deletedRevision && store.history().count == deletedHistory
      && store.snapshot().document.transactions.isEmpty,
    "Speichern eines alten Entwurfs kann eine gelöschte Buchung nicht wieder anlegen.")

  model.undo()
  try expect(
    model.document.transactions == [deposit] && model.documentRevision != editing.document.revision,
    "Rückgängig stellt den Inhalt wieder her und vergibt eine neue Revision.")
  let restoredRevision = model.documentRevision
  try expect(
    !editing.commit(in: model, { model.deleteTransaction(deposit.id) }) && model.error != nil
      && model.documentRevision == restoredRevision
      && store.snapshot().document.transactions == [deposit],
    "Eine alte Löschaktion kann den durch Rückgängig wiederhergestellten Eintrag nicht löschen.")

  let accountEdit = EditorSession(document: DocumentStamp(model))
  try expect(
    model.updateDocument("Konto umbenannt") { $0.accounts[0].name = "Abrechnung aktuell" },
    "Das geöffnete Projekt kann eine spätere Änderung unabhängig speichern.")
  let renamedRevision = model.documentRevision
  try expect(
    !accountEdit.commit(
      in: model,
      {
        model.updateDocument("Alter Entwurf") { $0.accounts[0].name = "Abrechnung alt" }
      }) && model.documentRevision == renamedRevision
      && store.snapshot().document.accounts.first?.name == "Abrechnung aktuell",
    "Ein veralteter Stammdatenentwurf überschreibt keinen neueren Kontonamen.")

  var dormant = account
  dormant.retired = true
  try expect(
    FirstBookingAction(PortfolioDocument(accounts: [dormant])) == .addAccount
      && FirstBookingAction(PortfolioDocument(portfolios: [Portfolio(id: "depot", name: "Depot")]))
        == .addAccount,
    "Ein reines Depot oder inaktive Konten werden nicht als Einzahlungskonto vorgeschlagen.")
  return count
}
