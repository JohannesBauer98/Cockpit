import PlanningState
import BookingsState
import AppSession
import AppContracts
import Combine
import DesignSystem
import FeatureBookings
import FeatureImports
import FeaturePlanning
import FeatureSecurities
import FeatureSettings
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

@testable import CockpitApp

@MainActor private final class FeatureDocument: DocumentEditing {
  var document: PortfolioDocument
  var documentIdentity = UUID()
  var documentRevision: Int64 = 1
  var databaseReady = true
  var error: String?
  var status = ""
  var writes = 0
  var backgroundWrites = 0
  init(_ document: PortfolioDocument) { self.document = document }
  func saveDocument(_ updated: PortfolioDocument, description: String, statusMessage: String?)
    -> Bool
  {
    document = updated
    documentRevision += 1
    writes += 1
    error = nil
    return true
  }
  func updateDocument(
    _ description: String, statusMessage: String?, _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool {
    var updated = document
    do {
      try edit(&updated)
      return saveDocument(updated, description: description, statusMessage: statusMessage)
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  func saveDocumentInBackground(
    _ updated: PortfolioDocument, description: String, statusMessage: String?, expected: DocumentStamp
  ) async -> Bool {
    guard expected == DocumentStamp(self) else { return false }
    backgroundWrites += 1
    return saveDocument(updated, description: description, statusMessage: statusMessage)
  }
}

struct FeatureBoundarySuite: ViewCheckSuite {
  static let name = "view.feature.boundaries"
  @MainActor static func run() async throws {
    try await checkBaseCurrencyCommit()
    let document = FeatureDocument(
      PortfolioDocument(accounts: [Account(id: "cash", name: "Cash", currency: "EUR")]))
    let bookings = BookingsStore()
    bookings.model = document
    let deposit = Transaction(
      id: "deposit", ownerType: "account", ownerId: "cash", type: "DEPOSIT",
      date: "2025-01-01", amount: "23.45", currency: "EUR", shares: "0")
    try require(
      bookings.saveTransaction(deposit) && document.document.transactions == [deposit],
      "Booking state writes through a DocumentEditing test double without AppModel")
    let stamp = DocumentStamp(document)
    try require(
      !bookings.deleteTransactions(
        [deposit.id], expectedIdentity: UUID(), expectedRevision: stamp.revision)
        && document.writes == 1, "A foreign document identity cannot delete the selection")
    try require(
      !bookings.deleteTransactions(
        [deposit.id], expectedIdentity: stamp.identity, expectedRevision: stamp.revision - 1)
        && document.writes == 1, "A stale revision cannot delete the selection")
    try require(
      bookings.deleteTransactions(
        [deposit.id], expectedIdentity: stamp.identity, expectedRevision: stamp.revision)
        && document.document.transactions.isEmpty,
      "The current selection deletes through the document contract")
    var settings = SettingsDraft(document: document.document)
    settings.currency = "usd"
    let staleSettings = DocumentStamp(document)
    let currencySaved = await settings.save(in: document, expected: staleSettings)
    try require(
      currencySaved && document.document.baseCurrency == "USD" && document.backgroundWrites == 1,
      "The settings draft normalizes currency and hands the change to the background writer")
    let writes = document.writes
    settings.currency = "GBP"
    let staleCurrencySaved = await settings.save(in: document, expected: staleSettings)
    try require(!staleCurrencySaved && document.writes == writes,
      "A stale settings draft cannot overwrite a committed currency")
    settings.currency = "invalid"
    let invalidCurrencySaved = await settings.save(in: document, expected: DocumentStamp(document))
    try require(
      !invalidCurrencySaved && document.writes == writes
        && document.document.baseCurrency == "USD",
      "An invalid settings draft leaves the document unchanged")
    let planning = PlanningStore()
    planning.model = document
    await planning.runDuePlans()
    try require(
      document.writes == writes,
      "Planning state without due plans leaves the supplied document unchanged")
    let active = Security(id: "active", name: "Example AG", currency: "EUR", isin: "DE1234567890")
    let inactive = Security(id: "inactive", name: "Example retired", currency: "EUR", retired: true)
    try require(
      SecurityFilter(search: "1234", visibility: .active, members: nil).includes(active),
      "Security filtering searches security identifiers without a view")
    try require(
      !SecurityFilter(search: "Example", visibility: .active, members: nil).includes(inactive),
      "The default security filter excludes inactive assets")
    try require(
      !SecurityFilter(search: "", visibility: .all, members: []).includes(active),
      "An empty watchlist remains an empty selection")
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let previousCostMethod = UserDefaults.standard.object(forKey: "costMethod")
    defer {
      if let previousCostMethod {
        UserDefaults.standard.set(previousCostMethod, forKey: "costMethod")
      } else {
        UserDefaults.standard.removeObject(forKey: "costMethod")
      }
    }
    let model = AppModel(dataDirectory: directory, catalogDefaults: nil)
    var observations = 0
    let subscription = model.objectWillChange.sink { observations += 1 }
    model.reportSettings.costMethod = "moving-average"
    try require(
      observations > 0 && model.costMethod == "moving-average",
      "Owned report settings forward observation to the compatibility interface")
    withExtendedLifetime(subscription) {}
    let database = directory.appendingPathComponent("document.sqlite")
    await model.createDatabase(database)
    let saved = PortfolioDocument(accounts: [
      Account(id: "original", name: "Original", currency: "EUR")
    ])
    try require(model.saveDocument(saved), "The composed session saves the isolated document")
    let beforeSave = DocumentStamp(model)
    var edited = saved
    edited.accounts[0].name = "Background update"
    let applied = await model.saveDocumentInBackground(edited, description: "Background update", expected: beforeSave)
    try require(applied && model.document.accounts == edited.accounts
      && model.documentRevision == beforeSave.revision + 1 && model.portfolioWritePhase == nil,
      "A background save publishes the committed document and clears its progress status")
    let rejected = await model.saveDocumentInBackground(saved, description: "Stale update", expected: beforeSave)
    try require(!rejected && model.document.accounts == edited.accounts,
      "A stale background save cannot replace a newer revision")
    let restored = await model.saveDocumentInBackground(saved, description: "Restore fixture", expected: DocumentStamp(model))
    try require(restored, "The current revision can still be saved after rejecting a stale write")
    let input = directory.appendingPathComponent("replacement.xml")
    try exportPortfolioXML(
      PortfolioDocument(accounts: [Account(id: "replacement", name: "Replacement", currency: "EUR")]
      )
    )
    .write(to: input, atomically: true, encoding: .utf8)
    let beforePrompt = DocumentStamp(model)
    var prompted = false
    model.documentSession.confirmXMLReplacement = { imported, url in
      prompted = imported.accounts.first?.id == "replacement" && url == input
      return false
    }
    model.importXML(input)
    try require(
      prompted && DocumentStamp(model) == beforePrompt && model.document.accounts == saved.accounts,
      "Cancelling an injected replacement prompt leaves the document and revision unchanged")
    model.documentSession.confirmXMLReplacement = { [weak model] _, _ in
      model?.endDatabaseSession()
      return true
    }
    model.importXML(input)
    await model.openDatabase(database)
    try require(
      model.document.accounts == saved.accounts,
      "A document invalidated during confirmation cannot commit the imported replacement")
    model.endDatabaseSession()
    model.documentSession.confirmXMLReplacement = nil
    var captured: URL?
    let backup = DatabaseBackupRequest { captured = $0 }
    let target = directory.appendingPathComponent("backup.sqlite")
    try backup.write(to: target)
    try require(
      captured == target,
      "File panels receive a captured backup operation without exposing the store")
  }
}

@MainActor private func checkBaseCurrencyCommit() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cockpit-currency-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = try PortfolioStore.createNew(folder.appendingPathComponent("portfolio.sqlite"))
  let model = AppModel(store: store)
  var draft = SettingsDraft(document: model.document)
  draft.currency = "usd"
  let expected = DocumentStamp(model)
  let initialCurrency = model.document.baseCurrency
  var savingStates: [Bool] = []
  var displayedDuringSave: String?
  let observation = model.documentSession.$isSavingPortfolio.sink { saving in
    savingStates.append(saving)
    if saving { displayedDuringSave = model.document.baseCurrency }
  }

  let accepted = await draft.save(in: model, expected: expected)
  observation.cancel()
  let committed = try store.snapshot()
  try require(accepted && savingStates == [false, true, false] && displayedDuringSave == initialCurrency,
    "The settings save reports progress while the session still displays the previous currency")
  try require(model.document.baseCurrency == "USD" && committed.document.baseCurrency == "USD"
    && committed.info.revision == expected.revision + 1 && model.history.count == 1,
    "The session publishes the currency from the committed SQLite revision and records one history entry")

  await model.moveHistoryInBackground(redo: false)
  let restored = try store.snapshot()
  try require(model.document.baseCurrency == initialCurrency && restored.document.baseCurrency == initialCurrency,
    "Undo restores the original currency in the session and database")
}
