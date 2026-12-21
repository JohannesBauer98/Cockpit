@testable import CockpitApp
import MarketDataState
import Foundation
import PortfolioCore
import PortfolioMarketData
import PortfolioPersistence

@MainActor private final class QuoteDownloadFixture {
  var historyCalls: [String] = []
  var latestCalls = 0
  var response = [Price(date: "2026-11-06", value: "12")]
  var live: LatestQuote?
  var today = "2026-11-08"
  var providerFailure = false
  var currencyConflict = false
  var providerWarnings = false
  var pause: CheckedContinuation<Void, Never>?
  var pauseDownload = false
}

@MainActor func runAppModelQuoteRefreshChecks() async throws -> Int {
  var checks = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    checks += 1
  }
  var security = Security(id: "quote", name: "Quote fixture", currency: "EUR", ticker: "TEST",
    feed: "YAHOO", prices: [Price(date: "2026-11-06", value: "12")])
  var listing = Security(id: "listing", name: "NASDAQ 100", currency: "EUR",
    isin: "IE0000000001", ticker: "HISTORY.DE", feed: "YAHOO",
    feedProperties: ["TICKER-SYMBOL-LATEST": "LATEST.F"])
  let historyIdentity = quoteWarningIdentity(listing)
  let latestIdentity = quoteWarningIdentity(listing, latest: true)
  try expect(historyIdentity == "NASDAQ 100 (ISIN: IE0000000001 · Ticker: HISTORY.DE · Währung: EUR)"
    && latestIdentity.contains("Ticker: LATEST.F") && !latestIdentity.contains("HISTORY.DE"),
    "Quote notices identify the ISIN, currency and actual history or latest listing")
  var sameName = listing
  sameName.isin = "IE0000000002"
  try expect(quoteWarningIdentity(sameName) != historyIdentity,
    "Same-name listings with the same ticker remain distinct by ISIN")
  listing.isin = "  "
  listing.wkn = " A12345 "
  listing.ticker = " "
  try expect(quoteWarningIdentity(listing) == "NASDAQ 100 (WKN: A12345 · Währung: EUR)",
    "Missing or blank ISINs fall back to the trimmed WKN without empty labels")
  listing.wkn = nil
  try expect(quoteWarningIdentity(listing) == "NASDAQ 100 (ID: listing · Währung: EUR)",
    "A security without public identifiers retains its exact internal ID")
  listing.ticker = "^NDX"
  try expect(quoteWarningIdentity(listing).contains("Ticker: ^NDX")
    && !quoteWarningIdentity(listing).contains("ID:"),
    "Indices and crypto without an ISIN use their available ticker")
  let freshness = quoteFreshnessWarnings([sameName, listing], asOf: "2026-11-08").map(\.message)
  try expect(freshness.count == 2 && freshness[0].contains("IE0000000002")
    && freshness[1].contains("Ticker: ^NDX"),
    "Freshness warnings identify same-name instruments separately")
  for day in ["2026-11-06", "2026-11-07", "2026-11-08", "2026-11-09"] {
    try expect(quoteFreshnessWarnings([security], asOf: day).isEmpty,
      "A Friday quote stays current over the weekend and at the three-day boundary")
  }
  try expect(quoteFreshnessWarnings([security], asOf: "2026-11-10").count == 1,
    "A quote older than three calendar days needs attention")
  security.latest = Price(date: "2026-11-10", value: "13")
  try expect(quoteFreshnessWarnings([security], asOf: "2026-11-10").isEmpty,
    "A valid separate latest quote establishes freshness")
  security.latest = nil
  security.retired = true
  try expect(quoteFreshnessWarnings([security], asOf: "2026-11-10").isEmpty,
    "Retired securities do not trigger freshness warnings")
  security.retired = false
  try expect(quoteHistoryStart(for: security, asOf: "2026-11-08") == "2026-10-11",
    "Refresh revisits four weeks to fill recent historical gaps")
  security.prices = [Price(date: "2026-09-01", value: "12")]
  try expect(quoteHistoryStart(for: security, asOf: "2026-11-08") == "2026-09-01",
    "Longer absences catch up from the older last historical quote")
  security.prices = []
  try expect(quoteFreshnessWarnings([security], asOf: "2026-11-08").count == 1
    && quoteHistoryStart(for: security, asOf: "2026-11-08") == "2000-01-01",
    "Missing quotes need support and use the initial history range")
  for price in [Price(date: "2026-11-09", value: "12"),
    Price(date: "2026-02-30", value: "12"), Price(date: "2026-11-06", value: "0")] {
    security.prices = [price]
    try expect(quoteFreshnessWarnings([security], asOf: "2026-11-08").count == 2,
      "Future dates, invalid dates and non-positive quotes cannot establish freshness")
  }
  var customPolicy = Security(
    id: "custom-policy", name: "Custom policy", currency: "EUR", feed: "GENERIC-JSON")
  try expect(!canAutomaticallyDownloadQuotes(for: customPolicy, latest: false)
    && !canAutomaticallyDownloadQuotes(for: customPolicy, latest: true),
    "Automatic updates reject inherited generic JSON history and latest sources")
  customPolicy.feed = "YAHOO"
  customPolicy.latestFeed = "GENERIC_HTML_TABLE"
  try expect(canAutomaticallyDownloadQuotes(for: customPolicy, latest: false)
    && !canAutomaticallyDownloadQuotes(for: customPolicy, latest: true),
    "Automatic updates retain a built-in history source while rejecting a separate generic latest source")
  customPolicy.latestFeed = "YAHOO"
  try expect(canAutomaticallyDownloadQuotes(for: customPolicy, latest: false)
    && canAutomaticallyDownloadQuotes(for: customPolicy, latest: true),
    "Automatic updates preserve built-in history and latest providers")

  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "vermoegen-quote-refresh-" + UUID().uuidString, isDirectory: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = try PortfolioStore.createNew(directory.appendingPathComponent("quotes.sqlite"))
  security.isin = "IE0000000001"
  security.feedProperties = ["TICKER-SYMBOL-LATEST": "LATEST.F"]
  security.prices = [Price(date: "2026-10-01", value: "10")]
  try store.save(PortfolioDocument(securities: [security]), name: "Quote fixture",
    description: "Fixture", recordHistory: false)
  let fixture = QuoteDownloadFixture()
  var downloads = QuoteDownloads()
  downloads.today = { "2026-11-08" }
  downloads.historical = { _, from, _, _ in
    fixture.historyCalls.append(from)
    if fixture.pauseDownload { await withCheckedContinuation { fixture.pause = $0 } }
    if fixture.currencyConflict { throw QuoteCurrencyConflict(provider: "Yahoo", quoted: "USD", expected: "EUR") }
    if fixture.providerFailure { throw MarketDataError.invalid("Synthetic provider failure") }
    return QuoteResult(prices: fixture.response,
      warnings: fixture.providerWarnings ? ["Synthetic history note"] : [], source: "Offline fixture")
  }
  downloads.latest = { _, _, _ in
    fixture.latestCalls += 1
    if fixture.currencyConflict { throw QuoteCurrencyConflict(provider: "Yahoo", quoted: "USD", expected: "EUR") }
    if fixture.providerFailure { throw MarketDataError.invalid("Synthetic latest failure") }
    return fixture.providerWarnings
      ? LatestQuote(price: Price(date: "2026-11-06", value: "12"), source: "Offline fixture",
          warnings: ["Synthetic latest note"]) : fixture.live
  }
  let model = AppModel(dataDirectory: directory, catalogDefaults: nil,
    automaticQuotes: true, quoteDownloads: downloads)
  func waitFor(_ condition: () -> Bool) async throws {
    for _ in 0..<1000 {
      if condition() { return }
      await Task.yield()
    }
    throw CheckFailure(description: "Quote refresh did not complete")
  }
  func finish() async throws { try await waitFor { !model.quoteUpdating } }
  await model.openDatabase(store.url)
  try expect(model.quoteUpdating, "Opening SQLite starts quotes without a manual action")
  try await finish()
  try expect(fixture.historyCalls == ["2026-10-01"] && fixture.latestCalls == 1,
    "Opening fetches historical and latest data exactly once")
  try expect(model.quoteWarnings.isEmpty && model.error == nil
    && model.document.securities[0].prices.last?.date == "2026-11-06",
    "Weekend refresh saves Friday data quietly")
  try expect(try store.snapshot().document.securities[0].prices.last?.value == "12"
    && store.history().count == 1, "Downloaded history is persisted as one undoable change")
  _ = model.reload()
  model.refresh()
  await model.openDatabase(store.url)
  await Task.yield()
  try expect(fixture.historyCalls.count == 1, "Reloading or reopening the active file does not duplicate requests")
  model.endDatabaseSession()
  fixture.response = []
  await model.openDatabase(store.url)
  try await finish()
  try expect(model.quoteWarnings.isEmpty && model.error == nil
    && (try store.history()).count == 1,
    "An empty weekend response causes neither a warning nor an empty history entry")
  model.endDatabaseSession()
  downloads.today = { "2026-11-10" }
  let staleModel = AppModel(dataDirectory: directory, catalogDefaults: nil,
    automaticQuotes: true, quoteDownloads: downloads)
  await staleModel.openDatabase(store.url)
  try await waitFor { !staleModel.quoteUpdating }
  try expect(staleModel.quoteWarnings.count == 1 && staleModel.error == nil,
    "A successful empty response still warns when saved data is older than three days")
  staleModel.endDatabaseSession()
  fixture.providerFailure = true
  await model.openDatabase(store.url)
  try await finish()
  try expect(model.quoteWarnings.contains { $0.contains("Synthetic provider failure") }
    && model.error == nil, "Automatic provider failures use the support notice without a modal alert")
  try expect(model.quoteWarnings.contains {
    $0.contains("ISIN: IE0000000001") && $0.contains("Ticker: TEST")
      && $0.contains("Historie") && $0.contains("Synthetic provider failure")
  } && model.quoteWarnings.contains {
    $0.contains("ISIN: IE0000000001") && $0.contains("Ticker: LATEST.F")
      && $0.contains("aktueller Kurs") && $0.contains("Synthetic latest failure")
  }, "Provider failures identify the affected listing in both download paths")
  fixture.providerFailure = false
  fixture.providerWarnings = true
  model.updateAllQuotes()
  try await finish()
  try expect(model.quoteWarnings.contains {
    $0.contains("Ticker: TEST") && $0.contains("Synthetic history note")
  } && model.quoteWarnings.contains {
    $0.contains("Ticker: LATEST.F") && $0.contains("Synthetic latest note")
  }, "Successful downloads retain listing identifiers on provider warnings")
  fixture.providerWarnings = false
  model.updateAllQuotes()
  try await finish()
  try expect(model.quoteWarnings.isEmpty && model.error == nil,
    "A successful retry clears the previous provider support notice")
  try expect(model.updateDocument { $0.securities[0].feedProperties?["TICKER-SYMBOL-LATEST"] = nil },
    "Use the same source for both paths in the currency-conflict fixture")
  fixture.currencyConflict = true
  let beforeConflict = model.document
  model.updateAllQuotes()
  try await finish()
  try expect(model.quoteWarnings.count == 1 && model.quoteWarnings[0].contains("USD")
    && model.quoteWarnings[0].contains("EUR") && model.document == beforeConflict
    && model.marketDataActivity.quotes.failed,
    "The coordinator bundles history/latest conflicts once and saves no foreign-currency quotes")
  try expect(model.updateDocument { $0.securities[0].skipsQuoteUpdates = true },
    "The quote-update exclusion saves as a portfolio edit")
  let savedExclusion = try store.read().securities[0]
  try expect(savedExclusion.skipsQuoteUpdates && savedExclusion.feed == security.feed
    && !hasQuoteSource(savedExclusion, mode: .historical) && !hasQuoteSource(savedExclusion, mode: .latest)
    && model.quoteWarnings.isEmpty
    && !quoteRetrievalActivity(model.marketDataActivity.quotes, for: model.document.securities).failed,
    "Saving the exclusion hides existing quote notices and disables both request modes")
  let callsBeforeReopening = (fixture.historyCalls.count, fixture.latestCalls)
  model.endDatabaseSession()
  await model.openDatabase(store.url)
  try expect(!model.quoteUpdating && model.quoteWarnings.isEmpty
    && (fixture.historyCalls.count, fixture.latestCalls) == callsBeforeReopening,
    "Opening the saved portfolio skips provider calls and freshness warnings for an excluded security")
  try expect(model.updateDocument { $0.securities[0].skipsQuoteUpdates = false },
    "Turning off the exclusion restores the configured sources")
  fixture.currencyConflict = false
  model.endDatabaseSession()
  fixture.response = [Price(date: "2026-11-06", value: "99")]
  fixture.pauseDownload = true
  await model.openDatabase(store.url)
  try await waitFor { fixture.pause != nil }
  try expect(model.updateDocument { $0.securities[0].name = "Edited while downloading" },
    "An edit can be saved while background quotes are downloading")
  fixture.pause?.resume()
  fixture.pause = nil
  try await finish()
  try expect(model.document.securities[0].prices.last?.value == "12"
    && model.document.securities[0].name == "Edited while downloading"
    && !model.quoteWarnings.isEmpty,
    "A changed revision discards downloaded results and preserves the user's edit")
  model.endDatabaseSession()
  await model.openDatabase(store.url)
  try await waitFor { fixture.pause != nil }
  let latestCallsBeforeExclusion = fixture.latestCalls
  try expect(model.updateDocument { $0.securities[0].skipsQuoteUpdates = true },
    "The exclusion can be saved while a quote request is running")
  fixture.pause?.resume()
  fixture.pause = nil
  try await finish()
  try expect(model.quoteWarnings.isEmpty && fixture.latestCalls == latestCallsBeforeExclusion
    && model.document.securities[0].prices.last?.value == "12",
    "An in-flight update stops before the next request and discards results for the excluded security")
  try expect(model.updateDocument { $0.securities[0].skipsQuoteUpdates = false },
    "Re-enable the source for the portfolio-switch check")
  model.endDatabaseSession()
  await model.openDatabase(store.url)
  try await waitFor { fixture.pause != nil }
  let other = try PortfolioStore.createNew(directory.appendingPathComponent("other.sqlite"))
  await model.openDatabase(other.url)
  fixture.pause?.resume()
  fixture.pause = nil
  for _ in 0..<10 { await Task.yield() }
  try expect(model.activeDatabaseURL == other.url && model.document.securities.isEmpty
    && !model.quoteUpdating && model.quoteWarnings.isEmpty,
    "Switching files cancels old work and prevents cross-portfolio results or warnings")
  model.endDatabaseSession()
  security.feed = "MANUAL"
  security.prices = []
  try store.save(PortfolioDocument(securities: [security]), name: "Manual fixture",
    description: "Manual", recordHistory: false)
  await model.openDatabase(store.url)
  try expect(!model.quoteUpdating && model.quoteWarnings.count == 1 && model.error == nil,
    "Missing data without a configured source gives useful support information without a failed request")
  model.endDatabaseSession()

  let refreshStore = try PortfolioStore.createNew(directory.appendingPathComponent("backfill.sqlite"))
  security.feed = "YAHOO"
  let existing = Price(date: "2026-11-05", value: "15")
  let missing = Price(date: "2026-11-06", value: "16")
  let provisional = Price(date: "2026-11-08", value: "18")
  security.prices = [existing]
  try refreshStore.save(PortfolioDocument(securities: [security]), name: "Backfill", recordHistory: false)
  fixture.pauseDownload = false
  fixture.response = [Price(date: existing.date, value: "100"), missing, provisional]
  fixture.live = LatestQuote(price: provisional, source: "Offline fixture")
  downloads.today = { fixture.today }
  let backfill = AppModel(dataDirectory: directory, catalogDefaults: nil,
    automaticQuotes: true, quoteDownloads: downloads)
  await backfill.openDatabase(refreshStore.url)
  try await waitFor { !backfill.quoteUpdating }
  try expect(backfill.document.securities[0].prices == [existing, missing]
    && backfill.document.securities[0].latest == provisional,
    "Opening fills the gap, preserves the saved price and stores today's price only as live data")
  let revision = backfill.documentRevision
  backfill.updateAllQuotes()
  try await waitFor { !backfill.quoteUpdating }
  try expect(backfill.documentRevision == revision, "An identical repeat writes no revision")
  fixture.live = LatestQuote(price: Price(date: provisional.date, value: "18.5"), source: "Offline fixture")
  backfill.updateAllQuotes()
  try await waitFor { !backfill.quoteUpdating }
  try expect(backfill.document.securities[0].latest?.value == "18.5"
    && backfill.document.securities[0].prices == [existing, missing],
    "A new intraday value replaces only the live quote")
  let closed = Price(date: provisional.date, value: "19")
  fixture.today = "2026-11-09"
  fixture.response = [closed]
  backfill.updateAllQuotes(mode: .historical)
  try await waitFor { !backfill.quoteUpdating }
  try expect(try refreshStore.read().securities[0].prices == [existing, missing, closed]
    && fixture.historyCalls.last == "2000-01-01", "A full backfill saves a completed day")
  backfill.endDatabaseSession()

  let customStore = try PortfolioStore.createNew(
    directory.appendingPathComponent("custom-quotes.sqlite"))
  let custom = Security(
    id: "custom", name: "Custom fixture", currency: "EUR", feed: "GENERIC-JSON",
    feedUrl: "https://example.org/{PAGE}",
    feedProperties: ["GENERIC-JSON-DATE": "$[*][0]", "GENERIC-JSON-CLOSE": "$[*][1]"],
    prices: [Price(date: "2026-11-08", value: "12")])
  try customStore.save(PortfolioDocument(securities: [custom]), name: "Custom quotes",
    description: "Fixture", recordHistory: false)
  downloads.today = { "2026-11-08" }
  fixture.response = custom.prices
  fixture.live = LatestQuote(price: custom.prices[0], source: "Offline fixture")
  let customCalls = (fixture.historyCalls.count, fixture.latestCalls)
  let customModel = AppModel(dataDirectory: directory, catalogDefaults: nil,
    automaticQuotes: true, quoteDownloads: downloads)
  await customModel.openDatabase(customStore.url)
  try await waitFor { !customModel.quoteUpdating }
  try expect((fixture.historyCalls.count, fixture.latestCalls) == customCalls
    && customModel.quoteWarnings.count == 1,
    "Opening a portfolio leaves custom quote addresses inactive and explains the manual trust step")
  customModel.updateAllQuotes()
  try await waitFor { !customModel.quoteUpdating }
  try expect(fixture.historyCalls.count == customCalls.0 + 1
    && fixture.latestCalls == customCalls.1 + 1,
    "A manual quote update still retrieves configured custom history and latest sources")
  customModel.endDatabaseSession()

  let rate = ExchangeRate(date: "2026-11-05", baseCurrency: "EUR", currency: "USD", rate: "1.1")
  let correction = ExchangeRate(date: rate.date, baseCurrency: "EUR", currency: "USD", rate: "1.2")
  let addition = ExchangeRate(date: "2026-11-06", baseCurrency: "EUR", currency: "USD", rate: "1.3")
  try expect(missingExchangeRates([correction, addition, addition], from: [rate]) == [addition]
    && missingExchangeRates([correction, addition], from: [rate, addition]).isEmpty,
    "A repeated ECB download preserves saved rates and appends each missing pair/date once")
  return checks
}

struct AppModelQuoteRefreshScenario: ViewCheckSuite {
  static let name = "session.automaticquotes"
  static func run() async throws { count += try await runAppModelQuoteRefreshChecks() }
}
