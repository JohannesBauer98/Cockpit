import AnalysisState
import AppContracts
import AppPresentation
import Foundation
import MarketDataState
import PortfolioCore
import PortfolioMarketData

@MainActor private final class ServiceDocument: DocumentEditing {
  var document: PortfolioDocument
  var documentIdentity = UUID()
  var documentRevision: Int64 = 1
  var databaseReady = true
  var error: String?
  var status = ""
  var writes = 0
  var acceptsWrites = true
  var descriptions: [String] = []
  init(_ document: PortfolioDocument) { self.document = document }
  func saveDocument(_ updated: PortfolioDocument, description: String, statusMessage: String?) -> Bool {
    guard acceptsWrites else { return false }
    document = updated
    documentRevision += 1
    writes += 1
    descriptions.append(description)
    if let statusMessage { status = statusMessage }
    error = nil
    return true
  }
  func updateDocument(_ description: String, statusMessage: String?,
    _ edit: (inout PortfolioDocument) throws -> Void) -> Bool {
    var candidate = document
    do {
      try edit(&candidate)
      return saveDocument(candidate, description: description, statusMessage: statusMessage)
    } catch { self.error = error.localizedDescription; return false }
  }
}

// Deliberately does not respond to cancellation: the check releases the old
// work and waits for it to finish, so it can detect a late publication or save.
@MainActor private final class ServiceGate<Value: Sendable> {
  private let value: Value
  private let entered = ServiceSignal()
  private var continuation: CheckedContinuation<Value, Never>?
  private var released = false

  init(_ value: Value) { self.value = value }

  func pause() async -> Value {
    await withCheckedContinuation {
      if released { $0.resume(returning: value) }
      else {
        precondition(continuation == nil)
        continuation = $0
      }
      entered.signal()
    }
  }

  func waitUntilPaused(at line: UInt = #line) async throws { try await entered.wait(at: line) }

  func release() {
    released = true
    continuation?.resume(returning: value)
    continuation = nil
  }
}

@MainActor private final class ServiceSignal {
  private var signaled = false
  private var continuation: CheckedContinuation<Void, Error>?

  func signal() {
    signaled = true
    continuation?.resume()
    continuation = nil
  }

  func wait(at line: UInt = #line) async throws {
    guard !signaled else { return }
    let deadline = Task {
      do { try await Task.sleep(for: .seconds(5)) } catch { return }
      let waiting = continuation
      continuation = nil
      waiting?.resume(throwing: CheckFailure(
        description: "Timed out after 5 seconds waiting for a shared service signal (line \(line))."))
    }
    defer { deadline.cancel() }
    try await withCheckedThrowingContinuation {
      precondition(continuation == nil)
      continuation = $0
    }
  }
}

private struct ServiceFixtureError: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

private let serviceDate = "2025-06-30"
private let serviceQuote = Price(date: "2025-06-27", value: "12")
private let serviceRate = ExchangeRate(date: "2025-06-27", baseCurrency: "EUR",
  currency: "USD", rate: "1.2")
private let serviceDividend = SecurityEvent(date: "2025-06-25", type: "DIVIDEND_PAYMENT",
  source: "Offline fixture", paymentDate: "2025-06-27", amount: "1.25", currency: "EUR")
private let servicePayer = Security(id: "dividend-fixture", name: "Dividend payer", currency: "EUR",
  isin: "DE0007164600")

struct SharedServicesSuite: ViewCheckSuite {
  static let name = "view.shared.services"

  @MainActor static func run() async throws {
    try checkReportSettings()
    try await checkReportRequests()
    try checkHomeCache()
    try checkBenchmarkScope()
    for policy in [MarketDataCoordinator.Policy.desktop, .phone] {
      try await checkQuotes(policy)
      try await checkDividends(policy)
      try await checkDividendCancellation(policy)
      try await checkExchangeRates(policy)
      try await checkExchangeRateQuoteOverlap(policy)
    }
  }

  @MainActor private static func checkReportSettings() throws {
    let date = Calendar.current.date(from: DateComponents(year: 2025, month: 6, day: 30))!
    let start = Calendar.current.date(from: DateComponents(year: 2025, month: 6, day: 1))!
    let desktop = ReportSettings(preferences: nil, today: date)
    let phone = ReportSettings(policy: .phone, preferences: nil, today: date)
    try require(desktop.period == .defaultReportingPeriod && phone.period == .defaultReportingPeriod,
      "Both platforms retain the current shared reporting default")
    desktop.period = .custom
    phone.period = .custom
    desktop.customStartDate = start
    phone.customStartDate = start
    try require(desktop.options.from == "2025-05-31" && phone.options.from == "2025-05-31",
      "Both platforms retain the preceding-close custom-period anchor")
    let suite = "Cockpit.report-settings." + UUID().uuidString
    let preferences = UserDefaults(suiteName: suite)!
    defer { preferences.removePersistentDomain(forName: suite) }
    let saved = ReportSettings(policy: .phone, preferences: preferences, today: date)
    saved.period = .custom
    saved.customStartDate = start
    let reopened = ReportSettings(policy: .phone, preferences: preferences, today: date)
    try require(reopened.options == saved.options, "Phone custom periods survive a settings reload")
  }

  @MainActor private static func quoteDownloads(pausingAt gate: ServiceGate<Void>? = nil) -> QuoteDownloads {
    var downloads = QuoteDownloads()
    downloads.today = { serviceDate }
    downloads.historical = { _, _, _, _ in
      if let gate { await gate.pause() }
      return QuoteResult(prices: [serviceQuote], warnings: [], source: "Offline fixture")
    }
    return downloads
  }

  @MainActor private static func checkQuotes(_ policy: MarketDataCoordinator.Policy) async throws {
    let security = Security(id: "service-security", name: "Service fixture", currency: "EUR",
      ticker: "TEST", feed: "YAHOO")
    let document = ServiceDocument(PortfolioDocument(securities: [security]))
    let revision = ServiceGate(())
    let replacement = ServiceGate(())
    defer { revision.release(); replacement.release() }
    var downloads = quoteDownloads()
    var gates = [revision, replacement]
    let historical = downloads.historical
    downloads.historical = { security, start, token, key in
      if !gates.isEmpty {
        let gate = gates.removeFirst()
        await gate.pause()
      }
      return try await historical(security, start, token, key)
    }
    let service = MarketDataCoordinator(authentication: PPAuthentication(), quoteDownloads: downloads,
      policy: policy)
    service.model = document
    service.updateQuotes([security], mode: .historical)
    try await revision.waitUntilPaused()
    document.documentRevision += 1
    revision.release()
    await service.quoteTask?.value
    try require(document.writes == 0 && !service.quoteWarnings.isEmpty && !service.quoteUpdating,
      "Both consumers reject quote results after a revision change")

    service.updateQuotes([security], mode: .historical)
    try await replacement.waitUntilPaused()
    let oldTask = service.quoteTask
    document.documentIdentity = UUID()
    service.cancelDocumentWork()
    replacement.release()
    await oldTask?.value
    try require(document.writes == 0 && service.quoteWarnings.isEmpty,
      "Replacing a document suppresses old quote results and warnings")

    document.acceptsWrites = false
    service.updateQuotes([security], mode: .historical)
    await service.quoteTask?.value
    try require(document.writes == 0 && service.quoteStatus == nil && !service.quoteWarnings.isEmpty,
      "A failed persistence operation never reports a successful quote update")
    document.acceptsWrites = true
    service.updateQuotes([security], mode: .historical)
    await service.quoteTask?.value
    try require(document.writes == 1 && service.quoteStatus != nil
      && document.descriptions.last == service.quoteStatus,
      "Both consumers save the same localized history and quote status")
    service.updateQuotes(document.document.securities, mode: .historical)
    await service.quoteTask?.value
    try require(document.writes == 1, "An identical quote response does not write an empty revision")
  }

  @MainActor private static func checkReportRequests() async throws {
    let stale = ServiceGate(())
    let superseded = ServiceGate(())
    let current = ServiceGate(())
    let late = ServiceGate(())
    let cancelled = ServiceGate(())
    defer { stale.release(); superseded.release(); current.release(); late.release(); cancelled.release() }
    var publicationGate: ServiceGate<Void>? = nil
    let calculator = OverviewCalculator(beforePublishing: {
      if let publicationGate { await publicationGate.pause() }
    })
    let input = PortfolioDocument()
    let stamp = DocumentStamp(identity: UUID(), revision: 1)
    var failures: [String] = []
    calculator.didFail = { failures.append($0) }
    func start(_ date: String, pauseAt gate: ServiceGate<Void>? = nil, scope: ReportScopeSelection = .client,
      isCurrent: @escaping @MainActor () -> Bool = { true }) throws -> Task<Void, Never>
    {
      publicationGate = gate
      calculator.refresh(document: input, options: OverviewOptions(date: date), scope: scope,
        today: serviceDate, includesClientOverview: true, cacheIdentity: stamp, isCurrent: isCurrent)
      guard let calculation = calculator.calculation else {
        throw CheckFailure(description: "Refresh did not start an asynchronous calculation")
      }
      return calculation
    }

    var stampIsCurrent = true
    let staleTask = try start("2025-06-25", pauseAt: stale, isCurrent: { stampIsCurrent })
    try await stale.waitUntilPaused()
    stampIsCurrent = false
    stale.release()
    await staleTask.value
    try require(!calculator.busy && calculator.overview == nil && calculator.homeOverview == nil
      && calculator.marketDataFreshness == nil && failures.isEmpty,
      "The current-document predicate rejects a completed report without leaving it busy")

    let oldTask = try start("2025-06-26", pauseAt: superseded, scope: .group("missing-group"))
    try await superseded.waitUntilPaused()
    let newTask = try start("2025-06-27", pauseAt: current)
    try await current.waitUntilPaused()
    superseded.release()
    await oldTask.value
    try require(calculator.busy && calculator.overview == nil && calculator.homeOverview == nil
      && calculator.marketDataFreshness == nil && calculator.error == nil && failures.isEmpty,
      "A superseded report cannot publish its error or clear the newer request's busy state")
    current.release()
    await newTask.value
    try require(!calculator.busy && calculator.overview?.date == "2025-06-27"
      && calculator.homeOverview == calculator.overview
      && calculator.marketDataFreshness?.valuationDate == "2025-06-27"
      && calculator.error == nil && calculator.homeError == nil && failures.isEmpty,
      "Only the newest report publishes its overview, home overview and freshness")

    let lateTask = try start("2025-06-26", pauseAt: late)
    try await late.waitUntilPaused()
    await (try start("2025-06-27")).value
    late.release()
    await lateTask.value
    try require(!calculator.busy && calculator.overview?.date == "2025-06-27"
      && calculator.homeOverview == calculator.overview && calculator.marketDataFreshness?.valuationDate == "2025-06-27",
      "A superseded result that finishes last cannot overwrite the newer report")

    let cancelledTask = try start("2025-06-27", pauseAt: cancelled)
    try await cancelled.waitUntilPaused()
    try require(calculator.busy && calculator.homeOverview?.date == "2025-06-27",
      "The running request retains the matching cached home")
    calculator.cancelDocumentWork()
    cancelled.release()
    await cancelledTask.value
    try require(!calculator.busy && calculator.overview == nil && calculator.homeOverview == nil
      && calculator.marketDataFreshness == nil && calculator.error == nil
      && calculator.homeError == nil && failures.isEmpty,
      "A cancelled result cannot republish an overview or restore the cleared home")
  }

  @MainActor private static func checkBenchmarkScope() throws {
    let early = Account(id: "early-cash", name: "Early cash account", currency: "EUR")
    let late = Account(id: "late-cash", name: "Late cash account", currency: "EUR")
    let security = Security(id: "benchmark", name: "Benchmark fixture", currency: "EUR", prices: [
      Price(date: "2025-01-01", value: "100"),
      Price(date: "2025-01-03", value: "120"),
      Price(date: "2025-01-05", value: "132"),
    ])
    let document = PortfolioDocument(securities: [security], accounts: [early, late], transactions: [
      Transaction(id: "early-deposit", ownerType: "account", ownerId: early.id, type: "DEPOSIT",
        date: "2025-01-02", amount: "100", currency: "EUR", shares: "0"),
      Transaction(id: "late-deposit", ownerType: "account", ownerId: late.id, type: "DEPOSIT",
        date: "2025-01-04", amount: "100", currency: "EUR", shares: "0"),
    ])
    let options = OverviewOptions(date: "2025-01-05")
    let client = try benchmarkReport(
      ReportAnalysisRequest(document: document, scope: .client, options: options), securityId: security.id)
    let scoped = try benchmarkReport(
      ReportAnalysisRequest(document: document, scope: .account(late.id), options: options),
      securityId: security.id)

    try require(client.timeline.map(\.date) == [
      "2025-01-01", "2025-01-02", "2025-01-03", "2025-01-04", "2025-01-05",
    ] && approximate(client.changePercent, 32),
      "The client benchmark aligns to the close before the first deposit across all accounts")
    try require(scoped.timeline.map(\.date) == ["2025-01-03", "2025-01-04", "2025-01-05"]
      && approximate(scoped.changePercent, 10),
      "The same unheld benchmark aligns to the selected account's later first deposit")
  }

  @MainActor private static func checkHomeCache() throws {
    let calculator = OverviewCalculator()
    let account = Account(id: "home-account", name: "Home fixture", currency: "EUR")
    let identity = UUID()
    let initial = DocumentStamp(identity: identity, revision: 1)
    let revised = DocumentStamp(identity: identity, revision: 2)
    let replaced = DocumentStamp(identity: UUID(), revision: 2)
    let originalOptions = OverviewOptions(date: serviceDate)
    let changedOptions = OverviewOptions(date: serviceDate, from: "2025-06-01")
    // Mark freshly calculated values even when their real results match.
    let group = PortfolioGroup(id: "home-group", name: "Home group", portfolioIds: [],
      accountIds: [account.id])
    let input = PortfolioDocument(accounts: [account], portfolioGroups: [group])
    func refresh(_ marker: String, options: OverviewOptions, stamp: DocumentStamp,
      scope: ReportScopeSelection = .client)
    {
      calculator.refresh(document: input, options: options, scope: scope, today: serviceDate,
        synchronous: true, includesClientOverview: true, cacheIdentity: stamp,
        transform: { value, _ in
          var marked = value
          marked.warnings.append(marker)
          return marked
        }, isCurrent: { true })
    }

    refresh("initial home", options: originalOptions, stamp: initial, scope: .group("missing-group"))
    let saved = calculator.homeOverview
    try require(saved?.warnings.last == "initial home" && calculator.overview == nil
      && calculator.homeError == nil && calculator.error != nil,
      "An invalid report selection does not remove the independent home overview")
    refresh("scoped report", options: originalOptions, stamp: initial, scope: .group(group.id))
    try require(calculator.homeOverview == saved && calculator.overview?.warnings.last == "scoped report"
      && calculator.error == nil,
      "Changing report scope recomputes the report and reuses the matching home")
    refresh("unused client transform", options: originalOptions, stamp: initial)
    try require(calculator.homeOverview == saved && calculator.overview == saved,
      "A matching client report uses the cached home result")
    refresh("options changed", options: changedOptions, stamp: initial)
    try require(calculator.homeOverview?.warnings.last == "options changed",
      "Changing options alone invalidates the home cache")
    refresh("revision changed", options: changedOptions, stamp: revised)
    try require(calculator.homeOverview?.warnings.last == "revision changed",
      "Changing revision alone invalidates the home cache")
    refresh("identity changed", options: changedOptions, stamp: replaced)
    try require(calculator.homeOverview?.warnings.last == "identity changed",
      "Changing identity alone invalidates the home cache")
    calculator.cancelDocumentWork()
    refresh("after reset", options: changedOptions, stamp: replaced)
    try require(calculator.homeOverview?.warnings.last == "after reset",
      "Cancelling document work discards the cached home")
  }

  @MainActor private static func checkDividends(_ policy: MarketDataCoordinator.Policy) async throws {
    let retired = Security(id: "retired", name: "Retired payer", currency: "EUR",
      isin: "DE0007164600", retired: true)
    let invalid = Security(id: "invalid", name: "No ISIN", currency: "EUR")
    let document = ServiceDocument(PortfolioDocument(securities: [servicePayer, retired, invalid]))
    let firstDownload = ServiceGate([serviceDividend])
    defer { firstDownload.release() }
    let providerError = ServiceFixtureError("Offline dividend failure")
    var key: String? = nil
    var result = Result<[SecurityEvent], ServiceFixtureError>.success([serviceDividend])
    var requestedIDs: [String] = []
    var downloads = DividendDownloads()
    downloads.readKey = { key }
    downloads.events = { security, apiKey in
      guard apiKey == "fixture-key" else { throw ServiceFixtureError("Wrong fixture key") }
      requestedIDs.append(security.id)
      if requestedIDs.count == 1 { return await firstDownload.pause() }
      return try result.get()
    }
    let service = MarketDataCoordinator(authentication: PPAuthentication(), dividendDownloads: downloads,
      policy: policy)
    service.model = document
    service.updateDividends(securityIds: [invalid.id])
    try require(document.error == L10n.text("None of the selected securities has a valid ISIN.")
      && service.dividendTask == nil, "Dividends reject an ineligible selection before downloading")
    service.updateDividends()
    try require(document.error == L10n.text("Enter a DivvyDiary API key in Settings.")
      && service.dividendTask == nil && requestedIDs.isEmpty,
      "Dividends require a configured key before downloading")

    key = "fixture-key"
    service.updateDividends()
    try await firstDownload.waitUntilPaused()
    try require(service.dividendUpdating && service.dividendProgress == 0
      && service.dividendTotal == 1 && requestedIDs == [servicePayer.id],
      "A bulk dividend update starts only for eligible active securities")
    document.document.securities[0].note = "Edited during download"
    document.documentRevision += 1
    firstDownload.release()
    await service.dividendTask?.value
    let saved = document.document
    let success = L10n.text("Dividend events updated for %@ securities (%@ added, %@ removed)",
      "1", "1", "0")
    try require(document.writes == 1 && saved.securities.first?.events == [serviceDividend]
      && saved.securities.first?.note == "Edited during download"
      && service.dividendProgress == 1 && !service.dividendUpdating && service.dividendWarnings.isEmpty
      && service.dividendStatus == success && document.status == success && document.descriptions == [success],
      "Both policies save validated events without overwriting an unrelated edit made during download")

    document.status = "Unchanged fixture status"
    service.updateDividends()
    await service.dividendTask?.value
    let noChange = L10n.text("No dividend events changed")
    try require(document.writes == 1 && document.document == saved && service.dividendWarnings.isEmpty
      && service.dividendStatus == noChange
      && document.status == (policy == .desktop ? noChange : "Unchanged fixture status"),
      "Repeating the same dividends skips persistence and follows each policy's status behavior")

    result = .failure(providerError)
    document.error = nil
    document.status = "Unchanged fixture status"
    service.updateDividends(securityIds: [retired.id])
    await service.dividendTask?.value
    let warning = "\(retired.name): \(providerError.localizedDescription)"
    try require(requestedIDs == [servicePayer.id, servicePayer.id, retired.id] && document.writes == 1
      && service.dividendProgress == 1 && !service.dividendUpdating && service.dividendWarnings == [warning]
      && service.dividendStatus == noChange
      && document.status == (policy == .desktop ? noChange : "Unchanged fixture status")
      && document.error == (policy == .desktop ? warning : nil),
      "An explicitly selected retired security can be retrieved; only desktop promotes warnings to errors")
  }

  @MainActor private static func checkDividendCancellation(_ policy: MarketDataCoordinator.Policy) async throws {
    let document = ServiceDocument(PortfolioDocument(securities: [servicePayer]))
    let validation = ServiceGate(())
    let manual = ServiceGate([serviceDividend])
    let replacement = ServiceGate([serviceDividend])
    defer { validation.release(); manual.release(); replacement.release() }
    var downloads = DividendDownloads()
    downloads.readKey = { "fixture-key" }
    var pausedDownload: ServiceGate<[SecurityEvent]>? = nil
    downloads.events = { _, _ in
      if let pausedDownload { return await pausedDownload.pause() }
      return [serviceDividend]
    }
    let service = MarketDataCoordinator(authentication: PPAuthentication(), dividendDownloads: downloads,
      policy: policy, beforeDividendValidation: { await validation.pause() })
    service.model = document
    service.updateDividends()
    try await validation.waitUntilPaused()
    document.documentRevision += 1
    document.document.securities[0].note = "Edited after candidate was made"
    validation.release()
    await service.dividendTask?.value
    let stale = L10n.text("The portfolio changed during validation. Please retrieve the dividend events again.")
    try require(document.writes == 0 && document.document.securities.first?.events == nil
      && document.document.securities.first?.note == "Edited after candidate was made"
      && document.error == stale && service.dividendStatus == nil && !service.dividendUpdating,
      "Both policies reject a stale dividend candidate after validation")

    document.error = nil
    document.status = "Unchanged fixture status"
    pausedDownload = manual
    service.updateDividends()
    try await manual.waitUntilPaused()
    service.cancelDividendUpdate()
    manual.release()
    await service.dividendTask?.value
    let cancelled = L10n.text("Dividend retrieval canceled")
    try require(document.writes == 0 && document.error == nil && service.dividendProgress == 0
      && !service.dividendUpdating && service.dividendStatus == cancelled
      && document.status == (policy == .desktop ? cancelled : "Unchanged fixture status"),
      "Cancelling during retrieval suppresses events and keeps cancellation status policy specific")

    pausedDownload = replacement
    service.updateDividends()
    try await replacement.waitUntilPaused()
    let oldTask = service.dividendTask
    document.documentIdentity = UUID()
    document.document = PortfolioDocument()
    document.status = "Replacement fixture"
    service.cancelDocumentWork()
    replacement.release()
    await oldTask?.value
    try require(document.writes == 0 && document.document.securities.isEmpty && document.error == nil
      && document.status == "Replacement fixture" && service.dividendStatus == nil
      && service.dividendWarnings.isEmpty && service.dividendProgress == 0 && service.dividendTotal == 0
      && !service.dividendUpdating,
      "Replacing the document suppresses results, progress and cancellation status from the old task")
  }

  @MainActor private static func checkExchangeRates(_ policy: MarketDataCoordinator.Policy) async throws {
    let existing = ExchangeRate(date: "2025-06-26", baseCurrency: "EUR", currency: "USD", rate: "1.1")
    let correction = ExchangeRate(date: existing.date, baseCurrency: "eur", currency: "usd", rate: "9")
    let document = ServiceDocument(PortfolioDocument(exchangeRates: [existing]))
    let downloaded = [correction, serviceRate, serviceRate]
    let error = ServiceFixtureError("Offline exchange-rate failure")
    let stale = ServiceGate(downloaded)
    let replacement = ServiceGate(downloaded)
    defer { stale.release(); replacement.release() }
    var requests = 0
    var pausedDownload: ServiceGate<[ExchangeRate]>? = stale
    var result = Result<[ExchangeRate], ServiceFixtureError>.success(downloaded)
    let service = MarketDataCoordinator(authentication: PPAuthentication(), policy: policy, downloadRates: {
      requests += 1
      if let pausedDownload { return await pausedDownload.pause() }
      return try result.get()
    })
    var persisted: [MarketDataActivity] = []
    service.model = document
    service.persistActivity = { persisted.append($0) }
    let success = L10n.text("Exchange rates updated")
    service.updateExchangeRates()
    try await stale.waitUntilPaused()
    service.updateExchangeRates()
    document.documentRevision += 1
    stale.release()
    await service.exchangeRateTask?.value
    let revisionWarning = L10n.text("The portfolio changed while you were choosing a file or confirming the action. Please start again.")
    try require(requests == 1 && !service.exchangeRatesUpdating,
      "An exchange-rate request in flight blocks a second request")
    if policy == .desktop {
      try require(document.writes == 1 && document.document.exchangeRates == [existing, serviceRate]
        && document.descriptions == [success] && document.status == success && document.error == nil,
        "Desktop adds each missing rate once and preserves stored rates despite a newer revision")
    } else {
      try require(document.writes == 0 && document.document.exchangeRates == [existing]
        && document.error == revisionWarning && persisted.isEmpty,
        "Phone rejects rates retrieved for an older revision without saving activity")
    }

    pausedDownload = nil
    service.updateExchangeRates()
    await service.exchangeRateTask?.value
    let successful = service.marketDataActivity.exchangeRates
    try require(document.writes == 1 && document.document.exchangeRates == [existing, serviceRate]
      && document.descriptions == [success] && document.status == success && document.error == nil
      && !successful.failed && successful.lastChecked != nil && successful.lastChecked == successful.lastSucceeded
      && successful.lastUpdated != nil && persisted.last == service.marketDataActivity,
      "Both policies persist successful exchange-rate activity and save only missing rates")
    service.updateExchangeRates()
    await service.exchangeRateTask?.value
    let repeated = service.marketDataActivity.exchangeRates
    try require(document.writes == 1 && !repeated.failed && repeated.lastUpdated == successful.lastUpdated
      && repeated.lastChecked == repeated.lastSucceeded && persisted.last == service.marketDataActivity
      && persisted.count == (policy == .desktop ? 3 : 2),
      "An identical response records a successful check without another write or update timestamp")

    let newRate = ExchangeRate(date: serviceDate, baseCurrency: "EUR", currency: "USD", rate: "1.3")
    result = .success([newRate])
    document.acceptsWrites = false
    service.updateExchangeRates()
    await service.exchangeRateTask?.value
    let failedSave = service.marketDataActivity.exchangeRates
    try require(document.writes == 1 && document.document.exchangeRates == [existing, serviceRate]
      && failedSave.failed && failedSave.lastUpdated == repeated.lastUpdated
      && failedSave.lastSucceeded == repeated.lastSucceeded && persisted.last == service.marketDataActivity,
      "A failed exchange-rate save records failure and leaves the last success and update intact")

    result = .failure(error)
    service.updateExchangeRates()
    await service.exchangeRateTask?.value
    let failedDownload = service.marketDataActivity.exchangeRates
    try require(document.writes == 1 && document.error == error.localizedDescription
      && failedDownload.failed && failedDownload.lastUpdated == repeated.lastUpdated
      && failedDownload.lastSucceeded == repeated.lastSucceeded && persisted.last == service.marketDataActivity,
      "A failed exchange-rate download surfaces the error and persists failed activity")

    document.acceptsWrites = true
    pausedDownload = replacement
    service.updateExchangeRates()
    try await replacement.waitUntilPaused()
    let oldTask = service.exchangeRateTask
    let persistedCount = persisted.count
    document.documentIdentity = UUID()
    document.document = PortfolioDocument()
    document.error = nil
    document.status = "Replacement fixture"
    service.cancelDocumentWork()
    replacement.release()
    await oldTask?.value
    try require(document.writes == 1 && document.document.exchangeRates == nil && document.error == nil
      && document.status == "Replacement fixture" && !service.exchangeRatesUpdating
      && service.marketDataActivity == MarketDataActivity() && persisted.count == persistedCount,
      "Replacing the document discards a pending exchange-rate response without persisting activity")
  }

  @MainActor private static func checkExchangeRateQuoteOverlap(_ policy: MarketDataCoordinator.Policy)
    async throws
  {
    let security = Security(id: "fx-quote", name: "Quote fixture", currency: "EUR", ticker: "TEST", feed: "YAHOO")
    let document = ServiceDocument(PortfolioDocument(securities: [security]))
    let quote = ServiceGate(())
    let fxReachedDecision = ServiceSignal()
    var waitingForQuote = false
    defer { quote.release() }
    let service = MarketDataCoordinator(authentication: PPAuthentication(), quoteDownloads: quoteDownloads(pausingAt: quote),
      policy: policy, downloadRates: { [serviceRate] }, willWaitForQuotes: {
        waitingForQuote = true
        fxReachedDecision.signal()
      })
    service.model = document
    // Wake the check whether rates wait for a quote or finish before it.
    service.persistActivity = { _ in fxReachedDecision.signal() }
    service.updateQuotes([security], mode: .historical)
    try await quote.waitUntilPaused()
    service.updateExchangeRates()
    try await fxReachedDecision.wait()
    if policy == .desktop {
      try require(waitingForQuote && service.exchangeRatesUpdating && document.writes == 0,
        "Desktop defers the FX write while the quote request is in flight")
    } else {
      try require(!waitingForQuote, "Phone does not wait for an in-flight quote")
      await service.exchangeRateTask?.value
      try require(!service.exchangeRatesUpdating && service.quoteUpdating && document.writes == 1
        && document.document.exchangeRates == [serviceRate],
        "Phone saves exchange rates without waiting for the quote request")
    }

    quote.release()
    await service.quoteTask?.value
    await service.exchangeRateTask?.value
    let fxStatus = L10n.text("Exchange rates updated")
    if policy == .desktop {
      try require(document.writes == 2 && document.descriptions.first == service.quoteStatus
        && document.descriptions.last == fxStatus && document.document.exchangeRates == [serviceRate]
        && document.document.securities.first?.prices == [serviceQuote],
        "Desktop saves quotes first and merges FX into the resulting revision")
    } else {
      try require(document.writes == 1 && document.descriptions == [fxStatus]
        && document.document.securities.first?.prices == [] && !service.quoteWarnings.isEmpty,
        "The phone quote request rejects its original revision after FX is saved")
    }
  }
}
