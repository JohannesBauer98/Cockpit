@testable import VermoegenApp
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
    "The empty portfolio offers account creation before any draft is saved.")

  let opening = EditorSession(document: DocumentStamp(model))
  let account = Account(id: "cash", name: "Verrechnung", currency: "EUR")
  let second = try PortfolioStore.createNew(folder.appendingPathComponent("other.sqlite"))
  let other = AppModel(store: second)
  try expect(
    model.documentRevision == other.documentRevision
      && model.documentIdentity != other.documentIdentity,
    "The second test file shares a revision number and has its own project identity.")
  try expect(
    !opening.commit(
      in: other,
      {
        other.updateDocument("Konto gespeichert") { $0.accounts.append(account) }
      }) && other.error != nil && second.snapshot().document.accounts.isEmpty
      && second.history().isEmpty,
    "An old draft cannot write to another project at the same revision.")
  try expect(
    opening.commit(
      in: model,
      {
        model.updateDocument("Konto gespeichert") { $0.accounts.append(account) }
      }) && FirstBookingAction(model.document) == .recordDeposit
      && store.snapshot().document.accounts == [account] && store.history().count == 1,
    "Saving the first account exposes the deposit action.")

  let depositDefaults = BookingDefaults(model.document, context: BookingContext(type: "DEPOSIT"))
  try expect(
    depositDefaults.ownerType == "account" && depositDefaults.ownerId == account.id
      && depositDefaults.type == "DEPOSIT" && depositDefaults.currency == account.currency,
    "The first deposit uses an allowed transaction type and the existing account.")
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
    "Saving creates the first transaction and clears the onboarding prompts.")

  let editing = EditorSession(document: DocumentStamp(model))
  try expect(model.deleteTransaction(deposit.id), "A second action deletes the transaction.")
  let deletedRevision = model.documentRevision
  let deletedHistory = try store.history().count
  var edited = deposit
  edited.amount = "80"
  try expect(
    !editing.commit(in: model, { model.saveTransaction(edited) }) && model.error != nil
      && model.documentRevision == deletedRevision && store.history().count == deletedHistory
      && store.snapshot().document.transactions.isEmpty,
    "A stale draft cannot recreate a deleted transaction.")

  model.undo()
  try expect(
    model.document.transactions == [deposit] && model.documentRevision != editing.document.revision,
    "Undo restores the contents and advances the revision.")
  let restoredRevision = model.documentRevision
  try expect(
    !editing.commit(in: model, { model.deleteTransaction(deposit.id) }) && model.error != nil
      && model.documentRevision == restoredRevision
      && store.snapshot().document.transactions == [deposit],
    "A stale delete action cannot remove the restored entry.")

  let accountEdit = EditorSession(document: DocumentStamp(model))
  try expect(
    model.updateDocument("Konto umbenannt") { $0.accounts[0].name = "Abrechnung aktuell" },
    "The open project can save a later change independently.")
  let renamedRevision = model.documentRevision
  try expect(
    !accountEdit.commit(
      in: model,
      {
        model.updateDocument("Alter Entwurf") { $0.accounts[0].name = "Abrechnung alt" }
      }) && model.documentRevision == renamedRevision
      && store.snapshot().document.accounts.first?.name == "Abrechnung aktuell",
    "A stale draft cannot overwrite the newer account name.")

  var dormant = account
  dormant.retired = true
  try expect(
    FirstBookingAction(PortfolioDocument(accounts: [dormant])) == .addAccount
      && FirstBookingAction(PortfolioDocument(portfolios: [Portfolio(id: "depot", name: "Depot")]))
        == .addAccount,
    "Deposit defaults exclude brokerage portfolios and inactive accounts.")
  return count
}

struct EditorSessionChecksScenario: ViewCheckSuite {
  static let name = "session.editorsessionchecks"
  static func run() throws { count += try runEditorSessionChecks() }
}
