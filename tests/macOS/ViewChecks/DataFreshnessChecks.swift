@testable import CockpitApp
import Foundation
import PortfolioCore
import PortfolioPersistence

@MainActor func runDataFreshnessChecks() async throws -> Int {
  var count = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    count += 1
  }
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = try PortfolioStore.createNew(directory.appendingPathComponent("portfolio.sqlite"))
  let other = try PortfolioStore.createNew(directory.appendingPathComponent("other.sqlite"))
  let document = PortfolioDocument(securities: [
    Security(id: "held", name: "Held", currency: "EUR", feed: "MANUAL",
      prices: [Price(date: "2026-11-06", value: "100")])
  ], portfolios: [Portfolio(id: "p", name: "Portfolio")], transactions: [
    Transaction(id: "buy", ownerType: "portfolio", ownerId: "p", type: "DELIVERY_INBOUND",
      date: "2026-01-02", amount: "100", currency: "EUR", shares: "1", securityId: "held")
  ])
  try store.save(document, name: "Freshness", description: "Fixture", recordHistory: false)
  let revision = try store.snapshot().info.revision
  let stamp = Date(timeIntervalSince1970: 1_800_000_000)
  var activity = MarketDataActivity()
  activity.quotes.finish(at: stamp, succeeded: true, changed: true)
  activity.quotes.finish(at: stamp.addingTimeInterval(60), succeeded: true, changed: false)
  try expect(activity.quotes.lastUpdated == stamp && activity.quotes.lastChecked == stamp.addingTimeInterval(60),
    "A successful unchanged retrieval does not invent a data-change time")
  activity.quotes.finish(at: stamp.addingTimeInterval(120), succeeded: false, changed: false)
  try expect(activity.quotes.failed && activity.quotes.lastSucceeded == stamp.addingTimeInterval(60)
    && activity.quotes.lastUpdated == stamp, "A failed request preserves successful retrieval and update times")
  try activity.save(database: store.url, directory: directory)
  try expect(try store.snapshot().info.revision == revision && store.history().isEmpty,
    "Activity writes leave the ledger revision and undo history unchanged")
  try expect(MarketDataActivity.load(database: store.url, directory: directory) == activity,
    "Retrieval activity survives reopening the portfolio")
  try expect(MarketDataActivity.load(database: other.url, directory: directory) == MarketDataActivity(),
    "Different portfolio files never share retrieval times")
  let model = AppModel(store: store)
  model.valuationDate = WorkbenchFormat.day("2026-11-06")!
  for _ in 0..<500 where model.busy { try await Task.sleep(for: .milliseconds(10)) }
  let snapshot = model.marketDataFreshness
  try expect(snapshot?.isCurrent == true && model.marketDataActivity == activity,
    "The app loads persisted retrieval history and computes freshness with its overview")
  func status(_ busy: Bool = false, _ updating: Bool = false, _ failed: Bool = false) -> DataFreshnessStatus {
    DataFreshnessStatus(snapshot: snapshot, busy: busy, updating: updating, failed: failed)
  }
  try expect(status() == .current && status(false, false, true) == .attention,
    "Current data is green, but a failed latest retrieval remains visible")
  try expect(status(true) == .checking && status(true, true) == .updating,
    "Calculation and retrieval have explicit non-green pending states")
  let quoteNotes = quoteAttentionMessages(["Provider note", "Provider note", "", "Source note"])
  try expect(quoteNotes == ["Provider note", "Source note"],
    "The toolbar count and details deduplicate the same quote findings in source order")
  try expect(DataFreshnessStatus(snapshot: snapshot, busy: false, updating: false,
    failed: false, quoteNoteCount: quoteNotes.count) == .attention,
    "Quote retrieval notes remain visible even when held security prices are current")
  try expect(DataFreshnessStatus(snapshot: nil, busy: false, updating: false,
    failed: false, quoteNoteCount: 1) == .attention,
    "A source warning remains accessible before a freshness snapshot is available")
  try expect(DataFreshnessStatus(snapshot: snapshot, busy: true, updating: true,
    failed: false, quoteNoteCount: 1) == .updating,
    "A retry reports its running state while preserving the source notes in its details")
  try expect(DataFreshnessStatus(snapshot: nil, busy: false, updating: false, failed: false) == .unavailable,
    "Unavailable calculations never fall back to green")
  try expect(model.commitReplacement(document, name: "Replacement", description: "Fixture",
      expected: DocumentStamp(model)), "The replacement follows the normal document guard")
  try expect(model.marketDataActivity == MarketDataActivity()
    && MarketDataActivity.load(database: store.url, directory: directory) == MarketDataActivity(),
    "Replacing a document invalidates old retrieval timestamps")
  await model.openDatabase(other.url)
  try expect(model.marketDataFreshness == nil && model.marketDataActivity == MarketDataActivity(),
    "Switching portfolio immediately clears the old status and times")
  for _ in 0..<500 where model.busy { try await Task.sleep(for: .milliseconds(10)) }
  try expect(DataFreshnessStatus(snapshot: model.marketDataFreshness, busy: false, updating: false, failed: false) == .notRequired,
    "An empty portfolio has a neutral state instead of a misleading green badge")
  try expect(try store.snapshot().info.revision == revision + 1,
    "Activity writes do not create portfolio revisions or undo steps")
  model.endDatabaseSession()
  try expect(model.marketDataFreshness == nil && model.marketDataActivity == MarketDataActivity(),
    "Closing a portfolio clears its data status")
  return count
}
