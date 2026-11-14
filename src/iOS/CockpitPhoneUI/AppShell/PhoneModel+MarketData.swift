import AnalysisState
import AppContracts
import AppPresentation
import AppSession
import BookingsState
import Combine
import Foundation
import ImportsState
import MarketDataState
import PlanningState
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor extension PhoneModel {
  func refreshMarketData() {
    guard !preview, isReady, !quoteUpdating, !updating else { return }
    let identity = stamp.identity
    let securities = document.securities.filter { $0.retired != true && hasQuoteSource($0) }
    let needsRates = marketDataFreshness?.exchangeRates.isEmpty == false
    if !securities.isEmpty { updateQuotes(securities, mode: .both, automatic: true) }
    if needsRates { updateRates(after: marketDataCoordinator.quoteTask, identity: identity) }
  }

  private func updateRates(after quotes: Task<Void, Never>?, identity: UUID) {
    Task { [weak self] in
      await quotes?.value
      guard let self, isReady, stamp.identity == identity else { return }
      updateExchangeRates()
    }
  }

  func previewIndexCurrencyRepair(security: Security, treatment: IndexQuoteTreatment,
                                  expected: DocumentStamp) async throws -> PortfolioDocument {
    let original = document
    let today = quoteDownloads.today()
    var historical: QuoteResult?
    var latest: LatestQuote?
    if treatment == .reload {
      var source = security
      source.currency = "USD"
      historical = try await quoteDownloads.historical(source, security.prices.map(\.date).min() ?? "2000-01-01", nil, nil)
      try Task.checkCancellation()
      latest = try await quoteDownloads.latest(source, nil, nil)
    }
    try Task.checkCancellation()
    guard expected == stamp else {
      throw ViewInputError(L10n.text("The portfolio changed. Close the correction and create a new preview."))
    }
    return try repairingYahooIndexCurrency(in: original, securityId: security.id, treatment: treatment,
      history: historical, latest: latest, asOf: today)
  }

  func applyIndexCurrencyRepair(_ candidate: PortfolioDocument, expected: DocumentStamp) throws -> Bool {
    guard session.requireCurrentDocument(expected) else { return false }
    guard let database = session.activeDatabaseURL, let backup = session.prepareBackup() else {
      throw ViewInputError(L10n.text("The database backup could not be created. No changes were saved."))
    }
    try validatePortfolioXMLMutation(candidate)
    let directory = database.deletingLastPathComponent().appendingPathComponent("Backups")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try backup.write(to: directory.appendingPathComponent("IndexCurrency-" + UUID().uuidString + ".sqlite"))
    guard session.requireCurrentDocument(expected) else { return false }
    let affected = Set(document.securities.filter { canRepairYahooIndexCurrency($0, in: document) }.map(\.id))
    let needsRates = document.baseCurrency != "USD"
    let title = L10n.text("Index quote currency corrected to USD")
    guard session.saveDocument(candidate, description: title, statusMessage: title) else { return false }
    updateQuotes(document.securities.filter { affected.contains($0.id) }, mode: .both)
    if needsRates { updateRates(after: marketDataCoordinator.quoteTask, identity: expected.identity) }
    return true
  }

  func updateExchangeRates() {
    guard !preview else { return }
    marketDataCoordinator.updateExchangeRates()
  }

  func updateQuotes(_ securities: [Security], mode: QuoteUpdateMode, automatic: Bool = false) {
    guard !preview else { return }
    let ids = Set(securities.map(\.id))
    marketDataCoordinator.updateQuotes(
      document.securities.filter { ids.contains($0.id) && hasQuoteSource($0, mode: mode) },
      mode: mode, automatic: automatic)
  }

  func cancelQuoteUpdate() { marketDataCoordinator.cancelQuoteUpdate() }
  func updateDividends(securityIDs: Set<String>? = nil) {
    guard !preview else { return }
    marketDataCoordinator.updateDividends(securityIds: securityIDs)
  }
  func cancelDividendUpdate() { marketDataCoordinator.cancelDividendUpdate() }

}
