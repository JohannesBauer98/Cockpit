@testable import CockpitApp
@testable import DesignSystem
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkSecurityDiscoveryProviders() throws {
  try checkSecurityEditorReveals()
  let newDraft = SecurityQuoteDraft()
  var newSecurity = Security(id: "new-yahoo", name: "New listing", currency: "EUR", ticker: "TEST.DE")
  try newDraft.apply(to: &newSecurity, original: nil)
  try require(
    SecurityDiscoveryProvider.defaultProvider == .yahoo && newSecurity.feed == "YAHOO"
      && newSecurity.latestFeed == nil && newDraft.latestEffectiveFeed == "YAHOO"
      && !newDraft.skipsQuoteUpdates,
    "New securities default to unadjusted Yahoo history and inherit that source for latest quotes")
  newSecurity.latestFeed = "PP"
  newSecurity.feedProperties = ["TICKER-SYMBOL-LATEST": "NEW.F"]
  let original = newSecurity
  var manual = SecurityQuoteDraft(original)
  manual.skipsQuoteUpdates = true
  try manual.apply(to: &newSecurity, original: original)
  let xml = try exportPortfolioXML(PortfolioDocument(securities: [newSecurity]))
  var imported = try parsePortfolioXML(xml)
  try require(SecurityQuoteDraft(imported.securities[0]).skipsQuoteUpdates
    && imported.securities[0].feed == original.feed && imported.securities[0].latestFeed == original.latestFeed,
    "PP XML preserves the Cockpit setting and both configured providers")
  let importedSecurity = imported.securities[0]
  var enabled = SecurityQuoteDraft(importedSecurity)
  enabled.skipsQuoteUpdates = false
  try enabled.apply(to: &imported.securities[0], original: importedSecurity)
  let restored = try parsePortfolioXML(exportPortfolioXML(imported))
  try require(!restored.securities[0].skipsQuoteUpdates && restored.securities[0].feedProperties == original.feedProperties,
    "Re-enabling downloads removes the exclusion and preserves the provider metadata")
  for feed in [nil, "MANUAL", "PP", "YAHOO", "YAHOO-ADJUSTEDCLOSE", "IMPORTED-PROVIDER"] as [String?] {
    let original = Security(
      id: "existing", name: "Existing listing", currency: "EUR", ticker: "EXISTING",
      feed: feed, latestFeed: "PP", feedProperties: ["preserved-provider-metadata": "original"],
      prices: [Price(date: "2025-06-01", value: "123.45")],
      latest: Price(date: "2025-06-02", value: "124.56"))
    var edited = original
    let draft = SecurityQuoteDraft(original)
    try draft.apply(to: &edited, original: original)
    try require(edited == original && draft.latestEffectiveFeed == "PP",
      "Editing an existing source preserves its identifiers, metadata and both quote collections")
    var switched = draft
    switched.feed = "YAHOO"
    try switched.apply(to: &edited, original: original)
    var expected = original
    expected.feed = "YAHOO"
    try require(edited == expected,
      "An explicit historical-source switch preserves identity, prices and the separate latest source")
  }
  for provider in [SecurityDiscoveryProvider.yahoo, .portfolioPerformance] {
    let suggested = discoveredSecurity(SecuritySearchResult(
      provider: provider.rawValue, symbol: "TEST", name: "Selected listing", currency: "EUR"))
    var selected = suggested
    try SecurityQuoteDraft(suggested).apply(to: &selected, original: nil)
    try require(selected.feed == provider.rawValue,
      "An explicit discovery selection takes precedence over the new-security default")
  }
  try require(
    SecurityDiscoveryProvider.allCases.map(\.rawValue) == [
      "PP", "YAHOO", "TWELVEDATA", "FINNHUB-CANDLE", "EODHISTORICALDATA", "LEEWAY", "COINGECKO",
      "DIVVYDIARY",
    ], "Alle acht Suchanbieter sind separat auswählbar")
  var keyReads: [QuoteAPIProvider] = []
  let publicKeys = try [SecurityDiscoveryProvider.portfolioPerformance, .yahoo].map { provider in
    try provider.credential { id in
      keyReads.append(id)
      return "unused-fixture"
    }
  }
  try require(
    keyReads.isEmpty && publicKeys.allSatisfy { $0 == nil },
    "PP and Yahoo search without Keychain credentials")
  let optionalKey = try SecurityDiscoveryProvider.coinGecko.credential { id in
    keyReads.append(id)
    return nil
  }
  try require(
    optionalKey == nil && keyReads == [.coinGecko],
    "CoinGecko can search with an optional demo key")
  keyReads = []
  let required = SecurityDiscoveryProvider.allCases.filter(\.requiresKey)
  for provider in required {
    _ = try provider.credential { id in
      keyReads.append(id)
      return "fixture"
    }
  }
  let missingKey = Result { try SecurityDiscoveryProvider.finnhub.credential { _ in nil } }
  guard case .failure = missingKey else {
    throw CheckFailure(description: "A search ran without its required key")
  }
  try require(
    keyReads == [.twelveData, .finnhub, .eodHistoricalData, .leeway, .divvyDiary],
    "A missing key blocks search for the provider that requires it")
  let leewayISIN = try SecurityDiscoveryProvider.leeway.searchQuery(" xx123456789q ")
  let divvyISIN = try SecurityDiscoveryProvider.divvyDiary.searchQuery(" us0378331005 ")
  try require(
    leewayISIN == "XX123456789Q" && divvyISIN == "US0378331005"
      && (try? SecurityDiscoveryProvider.divvyDiary.searchQuery("Apple")) == nil
      && (try? SecurityDiscoveryProvider.leeway.searchQuery("US0378331006")) == nil,
    "ISIN-Suchfelder normalisieren Eingaben und nutzen Leeways Originalprüfung inklusive Prefix-Ausnahme"
  )

  let price = Price(date: "2025-03-06", value: "123.45")
  let details = LatestQuoteDetails(high: "124", low: "121", volume: "0")
  let eod = discoveredSecurity(
    SecuritySearchResult(
      provider: "EODHISTORICALDATA", symbol: "TEST.US", name: "Beispiel", currency: "USD",
      latest: price, latestDetails: details), id: "search-eod")
  let differentCurrency = discoveryInitialQuote(
    eod.latest, details: eod.latestDetails, sourceCurrency: eod.currency, confirmedCurrency: "EUR")
  try require(
    eod.currency == "USD" && eod.latest == price && eod.latestDetails == details
      && differentCurrency.price == nil && differentCurrency.details == nil,
    "The EOD search quote and details retain their original currency")
  let uncertain = discoveredSecurity(
    SecuritySearchResult(
      provider: "EODHISTORICALDATA", symbol: "TEST.L", name: "Notierung", currency: "GBp",
      latest: price, latestDetails: details))
  let coin = discoveredSecurity(
    SecuritySearchResult(
      provider: "COINGECKO", symbol: "BTC", name: "Bitcoin",
      feedProperties: ["COINGECKOCOINID": "bitcoin"], latestFeed: "MANUAL"))
  let divvy = discoveredSecurity(
    SecuritySearchResult(
      provider: "MANUAL", symbol: "TEST", name: "Ausschüttung", currency: "EUR",
      isin: "US0378331005", wkn: "865985"))
  try require(
    uncertain.currency.isEmpty && uncertain.latest == nil && uncertain.latestDetails == nil
      && coin.currency.isEmpty && coin.latestFeed == "MANUAL"
      && coin.feedProperties?["COINGECKOCOINID"] == "bitcoin"
      && divvy.feed == "MANUAL" && divvy.wkn == "865985",
    "An ambiguous quote currency requires a choice and preserves the coin ID and manual Divvy source")
  let project = UUID()
  let generation = UUID()
  let request = SecurityDiscoveryRequest(
    project: project, generation: generation, provider: .finnhub, query: "TEST")
  try require(
    request
      == SecurityDiscoveryRequest(
        project: project, generation: generation, provider: .finnhub, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: UUID(), generation: generation, provider: .finnhub, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: project, generation: UUID(), provider: .finnhub, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: project, generation: generation, provider: .yahoo, query: "TEST")
      && request
        != SecurityDiscoveryRequest(
          project: project, generation: generation, provider: .finnhub, query: "OTHER"),
    "Changing portfolio, provider, or query or cancelling discards stale results")

  let partial = SecuritySearchResponse(
    results: [SecuritySearchResult(provider: "YAHOO", symbol: "TEST", name: "Treffer")],
    warnings: ["Yahoo-Symbolsuche war vorübergehend nicht verfügbar."], moreResultsAvailable: true)
  let answer = SecurityDiscoveryAnswer(request: request, response: partial)
  try require(
    answer.matching(request) == partial && answer.matching(request)?.results.count == 1,
    "Teilantwort hält echte Treffer, Warnung und nicht auswählbaren Weitere-Treffer-Hinweis getrennt"
  )
  let staleRequests = [
    SecurityDiscoveryRequest(
      project: UUID(), generation: generation, provider: .finnhub, query: "TEST"),
    SecurityDiscoveryRequest(
      project: project, generation: UUID(), provider: .finnhub, query: "TEST"),
    SecurityDiscoveryRequest(
      project: project, generation: generation, provider: .yahoo, query: "TEST"),
    SecurityDiscoveryRequest(
      project: project, generation: generation, provider: .finnhub, query: "OTHER"),
  ]
  try require(
    staleRequests.allSatisfy { answer.matching($0) == nil },
    "Treffer, Teilantwortwarnung und Weitere-Treffer-Hinweis verschwinden gemeinsam bei Wechsel oder Abbruch"
  )
  let originalResult = partial.results[0]
  var updated = originalResult
  updated.name = "Aktualisierter Treffer"
  updated.feedURL = "https://example.invalid/new"
  let refreshed = SecurityDiscoveryAnswer(
    request: request, response: SecuritySearchResponse(results: [updated]))
  let currentRow = refreshed.result(id: originalResult.id, matching: request).map {
    discoveredSecurity($0)
  }
  try require(
    currentRow?.name == updated.name && currentRow?.feedUrl == updated.feedURL
      && refreshed.result(id: "unbekannt", matching: request) == nil
      && staleRequests.allSatisfy { refreshed.result(id: originalResult.id, matching: $0) == nil },
    "Übernahme löst gleiche Treffer-ID im aktuellen gestempelten Ergebnis mit neuen Metadaten auf"
  )
}

struct CheckSecurityDiscoveryProvidersScenario: ViewCheckSuite {
  static let name = "securities.securitydiscoveryproviders"
  static func run() throws { try checkSecurityDiscoveryProviders() }
}

@MainActor private func checkSecurityEditorReveals() throws {
  let original = Security(
    id: "paused", name: "OpenAI", currency: "USD", feed: "MANUAL", latestFeed: "MANUAL")
  var draft = SecurityQuoteDraft(original)
  draft.skipsQuoteUpdates = true

  @MainActor func failedSave(_ expected: SecurityEditorSection, currency: String = "USD") throws
    -> SecurityEditorReveal
  {
    var row = original
    row.currency = currency
    var request: SecurityEditorReveal?
    do {
      try SecurityEditorReveal.apply(draft, to: &row, original: original) { request = $0 }
    } catch {
      guard let request else { throw CheckFailure(description: "Missing quote error target") }
      try require(request.section == expected, "Expected \(expected), got \(request.section)")
      return request
    }
    throw CheckFailure(description: "Invalid quote draft was accepted")
  }

  for provider in ["MFAPI", "AMFIINDIA"] {
    for historical in [true, false] {
      draft.feed = historical ? provider : "MANUAL"
      draft.latestQuote.feed = historical ? "MANUAL" : provider
      draft.schemeCode = "12345"
      _ = try failedSave(.identity)
      draft.schemeCode = ""
      _ = try failedSave(provider == "MFAPI" ? .sources : .identity, currency: "INR")
    }
  }

  draft.feed = "GENERIC_HTML_TABLE"
  draft.dateColumn = "0"
  draft.latestQuote.feed = "GENERIC-JSON"
  draft.latestQuote.json = ["FACTOR": "0"]
  let first = try failedSave(.historicalURL)
  let repeated = try failedSave(.historicalURL)
  try require(first != repeated, "Repeated Save must request another scroll to the same field")
  draft.feedURL = "https://example.invalid/history"
  _ = try failedSave(.table)
  draft.dateColumn = "1"
  draft.feed = "GENERIC-JSON"
  draft.jsonSettings = ["GENERIC-JSON-FACTOR": "0"]
  _ = try failedSave(.historicalPaths)
  draft.jsonSettings["GENERIC-JSON-DATE"] = "$.date"
  draft.jsonSettings["GENERIC-JSON-CLOSE"] = "$.close"
  _ = try failedSave(.historicalJSON)
  draft.jsonSettings["GENERIC-JSON-FACTOR"] = "1"
  _ = try failedSave(.latest)
  draft.latestQuote.url = "https://example.invalid/latest"
  _ = try failedSave(.latest)
  draft.latestQuote.json["DATE"] = "$.date"
  draft.latestQuote.json["CLOSE"] = "$.close"
  _ = try failedSave(.latestJSON)
}
