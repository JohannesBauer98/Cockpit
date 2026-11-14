import AnalysisState
import AppContracts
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

struct SharedServicesSuite: ViewCheckSuite {
  static let name = "view.shared.services"

  @MainActor static func run() async throws {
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

    for policy in [MarketDataCoordinator.Policy.desktop, .phone] {
      let security = Security(id: "service-security", name: "Service fixture", currency: "EUR",
        ticker: "TEST", feed: "YAHOO")
      let document = ServiceDocument(PortfolioDocument(securities: [security]))
      var started: CheckedContinuation<Void, Never>?
      var release: CheckedContinuation<Void, Never>?
      var downloads = QuoteDownloads()
      downloads.today = { "2025-06-30" }
      downloads.historical = { _, _, _, _ in
        started?.resume()
        started = nil
        await withCheckedContinuation { release = $0 }
        return QuoteResult(prices: [Price(date: "2025-06-27", value: "12")],
          warnings: [], source: "Offline fixture")
      }
      let service = MarketDataCoordinator(authentication: PPAuthentication(), quoteDownloads: downloads,
        policy: policy)
      service.model = document
      await withCheckedContinuation { continuation in
        started = continuation
        service.updateQuotes([security], mode: .historical)
      }
      document.documentRevision += 1
      release?.resume()
      await service.quoteTask?.value
      try require(document.writes == 0 && !service.quoteWarnings.isEmpty && !service.quoteUpdating,
        "Both consumers reject results after a revision change")

      await withCheckedContinuation { continuation in
        started = continuation
        service.updateQuotes([security], mode: .historical)
      }
      let oldTask = service.quoteTask
      document.documentIdentity = UUID()
      service.cancelDocumentWork()
      release?.resume()
      await oldTask?.value
      try require(document.writes == 0 && service.quoteWarnings.isEmpty,
        "Replacing a document suppresses old results and old warnings")

      downloads.historical = { _, _, _, _ in
        QuoteResult(prices: [Price(date: "2025-06-27", value: "12")], warnings: [], source: "Offline fixture")
      }
      let success = MarketDataCoordinator(authentication: PPAuthentication(), quoteDownloads: downloads,
        policy: policy)
      success.model = document
      document.acceptsWrites = false
      success.updateQuotes([security], mode: .historical)
      await success.quoteTask?.value
      try require(document.writes == 0 && success.quoteStatus == nil && !success.quoteWarnings.isEmpty,
        "A failed persistence operation never reports a successful quote update")
      document.acceptsWrites = true
      success.updateQuotes([security], mode: .historical)
      await success.quoteTask?.value
      try require(document.writes == 1 && document.descriptions.last == success.quoteStatus,
        "Both consumers save the same localized history and status")
      success.updateQuotes(document.document.securities, mode: .historical)
      await success.quoteTask?.value
      try require(document.writes == 1, "An identical quote response does not write an empty revision")
    }

    let calculator = OverviewCalculator()
    let input = PortfolioDocument()
    calculator.refresh(document: input, options: OverviewOptions(date: "2025-06-30"),
      scope: .group("missing-group"), today: "2025-06-30", synchronous: true,
      allowsMissingFreshness: true, includesClientOverview: true,
      cacheIdentity: DocumentStamp(identity: UUID(), revision: 1), isCurrent: { true })
    try require(calculator.homeOverview != nil && calculator.overview == nil
      && calculator.homeError == nil && calculator.error != nil,
      "An invalid report selection does not remove the independent home overview")
    calculator.refresh(document: input, options: OverviewOptions(date: "2025-06-30"),
      scope: .client, today: "2025-06-30", isCurrent: { false })
    calculator.cancelDocumentWork()
    await Task.yield()
    try require(!calculator.busy && calculator.overview == nil,
      "Cancelled report work cannot republish an overview")
  }
}
