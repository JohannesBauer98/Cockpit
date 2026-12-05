import MarketDataState
import AppContracts
import AppInterface
@testable import CockpitApp
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioMarketData
import PortfolioPersistence

struct IndexCurrencyRepairScenario: ViewCheckSuite {
  static let name = "session.indexcurrency"
  @MainActor static func run() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try PortfolioStore.createNew(directory.appendingPathComponent("index.sqlite"))
    let security = Security(id: "index", name: "S&P 500", currency: "EUR", ticker: "^GSPC",
      feed: "YAHOO", prices: [Price(date: "2026-11-06", value: "6000")])
    let original = PortfolioDocument(securities: [security])
    try store.save(original, name: "Index", description: "Fixture", recordHistory: false)
    let model = AppModel(store: store)
    let preview = try repairingYahooIndexCurrency(in: original, securityId: "index",
      treatment: .alreadyUSD, asOf: "2026-11-08")
    let stamp = DocumentStamp(model)
    var backups = 0
    let failed = await commitIndexCurrencyRepair(preview, expected: stamp, in: model) { _ in
      backups += 1
      throw CocoaError(.fileWriteNoPermission)
    }
    let failedHistory = try store.history()
    try require(!failed && model.document.securities[0].currency == "EUR" && failedHistory.isEmpty,
      "Backup failure leaves the database and undo history unchanged")
    count += 1
    let backupURL = directory.appendingPathComponent("backup.sqlite")
    let saved = await commitIndexCurrencyRepair(preview, expected: stamp, in: model) { request in
      backups += 1
      try await request.writeInBackground(to: backupURL)
    }
    try require(saved, "Reviewed preview commits after backup")
    count += 1
    let savedHistory = try store.history()
    try require(backups == 2 && model.document.securities[0].currency == "USD"
      && savedHistory.count == 1, "Repair is one atomic undoable save")
    count += 1
    let backup = try PortfolioStore.readBackup(backupURL)
    try require(backup.document.securities[0].currency == "EUR",
      "Backup contains the pre-repair currency")
    count += 1
    let stale = await commitIndexCurrencyRepair(preview, expected: stamp, in: model) { _ in backups += 1 }
    try require(!stale && backups == 2, "A stale preview is rejected before backup or mutation")
    count += 1
    model.undo()
    try require(model.document.securities[0].currency == "EUR", "Undo restores the original index currency")
    count += 1
    model.redo()
    try require(model.document.securities[0].currency == "USD", "Redo restores the reviewed correction")
    count += 1
    model.endDatabaseSession()
    let closed = await commitIndexCurrencyRepair(preview, expected: stamp, in: model) { _ in backups += 1 }
    try require(!closed, "Closing a portfolio invalidates its open repair preview")
    count += 1

    let conflict = QuoteCurrencyConflict(provider: "Yahoo", quoted: "USD", expected: "EUR")
    var issues = QuoteCurrencyIssues()
    issues.append(conflict, security: security, latest: false)
    issues.append(conflict, security: security, latest: true)
    let messages = issues.warnings.map(\.message)
    try require(messages.count == 1 && messages[0].contains("USD")
      && messages[0].contains("EUR") && messages[0].contains("^GSPC"),
      "History/latest conflicts share one finding with actionable listing metadata")
    count += 1
    var other = security
    other.id = "other"
    other.ticker = "^NDX"
    issues.append(conflict, security: other, latest: true)
    try require(issues.warnings.count == 2, "Different securities are not grouped")
    count += 1
    var excluded = security
    excluded.skipsQuoteUpdates = true
    let visible = visibleQuoteWarnings(issues.warnings, for: [excluded, other])
    try require(visible.count == 1 && visible[0].contains("^NDX"),
      "Excluding one security keeps the other security's provider warning")
    count += 1
    var retrieval = MarketDataActivity.Retrieval()
    retrieval.finish(at: .distantPast, succeeded: false, changed: false,
      failedSecurityIDs: [security.id, other.id])
    try require(quoteRetrievalActivity(retrieval, for: [excluded, other]).failed,
      "A failed retrieval still needs attention if another affected security is eligible")
    count += 1
    var separate = security
    separate.feedProperties = ["TICKER-SYMBOL-LATEST": "OTHER"]
    var distinct = QuoteCurrencyIssues()
    distinct.append(conflict, security: separate, latest: false)
    distinct.append(conflict, security: separate, latest: true)
    try require(distinct.warnings.count == 2 && distinct.warnings[1].message.contains("OTHER"),
      "An alternate latest listing keeps its own correction context")
    count += 1
  }
}
