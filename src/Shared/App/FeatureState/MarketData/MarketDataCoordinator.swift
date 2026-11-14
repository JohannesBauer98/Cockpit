import AppContracts
import AppPresentation
import Combine
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData

@MainActor package final class MarketDataCoordinator: ObservableObject {
  package enum Policy { case desktop, phone }
  package weak var model: (any DocumentEditing)?
  package var persistActivity: (MarketDataActivity) -> Void = { _ in }
  @Published package var marketDataActivity = MarketDataActivity()
  @Published package var quoteWarnings: [String] = []
  @Published package var quoteUpdating = false
  @Published package var quoteProgress = 0
  @Published package var quoteTotal = 0
  @Published package var quoteStatus: String?
  package private(set) var quoteSecurityIDs: Set<String> = []
  @Published package var configuredQuoteProviders: Set<String> = []
  package private(set) var quoteTask: Task<Void, Never>?
  @Published package var dividendUpdating = false
  @Published package var dividendProgress = 0
  @Published package var dividendTotal = 0
  @Published package var dividendWarnings: [String] = []
  @Published package var dividendStatus: String?
  package private(set) var dividendTask: Task<Void, Never>?
  package private(set) var exchangeRateTask: Task<Void, Never>?
  @Published package var exchangeRatesUpdating = false
  package let ppAuthentication: PPAuthentication
  private let quoteDownloads: QuoteDownloads
  private let dividendDownloads: DividendDownloads
  private let downloadRates: @MainActor () async throws -> [ExchangeRate]
  private let beforeDividendValidation: (@MainActor () async -> Void)?
  private let willWaitForQuotes: (@MainActor () -> Void)?
  private let policy: Policy

  package init(authentication: PPAuthentication, quoteDownloads: QuoteDownloads = QuoteDownloads(),
    dividendDownloads: DividendDownloads = DividendDownloads(), policy: Policy = .desktop,
    downloadRates: @escaping @MainActor () async throws -> [ExchangeRate] = { try await downloadECBRates() },
    beforeDividendValidation: (@MainActor () async -> Void)? = nil,
    willWaitForQuotes: (@MainActor () -> Void)? = nil)
  {
    ppAuthentication = authentication
    self.quoteDownloads = quoteDownloads
    self.dividendDownloads = dividendDownloads
    self.policy = policy
    self.downloadRates = downloadRates
    self.beforeDividendValidation = beforeDividendValidation
    self.willWaitForQuotes = willWaitForQuotes
  }

  package func cancelDocumentWork() {
    quoteTask?.cancel()
    quoteTask = nil
    quoteUpdating = false
    quoteWarnings = []
    quoteProgress = 0
    quoteTotal = 0
    quoteStatus = nil
    quoteSecurityIDs = []
    marketDataActivity = MarketDataActivity()
    dividendTask?.cancel()
    dividendTask = nil
    dividendUpdating = false
    dividendWarnings = []
    dividendProgress = 0
    dividendTotal = 0
    dividendStatus = nil
    exchangeRateTask?.cancel()
    exchangeRateTask = nil
    exchangeRatesUpdating = false
  }

  package func updateExchangeRates() {
    guard let model, model.databaseReady, !exchangeRatesUpdating else { return }
    let expected = DocumentStamp(model)
    exchangeRatesUpdating = true
    exchangeRateTask = Task {
      defer { if model.documentIdentity == expected.identity { exchangeRatesUpdating = false } }
      do {
        let rates = try await downloadRates()
        if policy == .desktop && quoteUpdating {
          willWaitForQuotes?()
          await quoteTask?.value
        }
        try Task.checkCancellation()
        guard model.documentIdentity == expected.identity else { return }
        if policy == .phone && DocumentStamp(model) != expected {
          model.error = L10n.text("The portfolio changed while you were choosing a file or confirming the action. Please start again.")
          return
        }
        let additions = missingExchangeRates(rates, from: model.document.exchangeRates)
        var saved = true
        if !additions.isEmpty {
          let message = L10n.text("Exchange rates updated")
          saved = model.updateDocument(message, statusMessage: message) { document in
            document.exchangeRates = (document.exchangeRates ?? []) + additions
          }
        }
        marketDataActivity.exchangeRates.finish(
          at: Date(), succeeded: saved, changed: saved && !additions.isEmpty)
        saveMarketDataActivity()
      } catch {
        guard !Task.isCancelled, model.documentIdentity == expected.identity else { return }
        marketDataActivity.exchangeRates.finish(at: Date(), succeeded: false, changed: false)
        saveMarketDataActivity()
        model.error = error.localizedDescription
      }
    }
  }

  package func updateQuotes(securityId: String, mode: QuoteUpdateMode = .both) {
    updateQuotes(model?.document.securities.filter { $0.id == securityId } ?? [], mode: mode)
  }

  package func updateQuotes(securityIds: Set<String>, mode: QuoteUpdateMode = .both) {
    updateQuotes(model?.document.securities.filter {
      securityIds.contains($0.id) && hasQuoteSource($0, mode: mode)
    } ?? [], mode: mode)
  }

  package func updateAllQuotes() { updateAllQuotes(mode: .both) }
  package func updateAllQuotes(mode: QuoteUpdateMode) {
    updateQuotes(model?.document.securities.filter {
      $0.retired != true && hasQuoteSource($0, mode: mode)
    } ?? [], mode: mode)
  }

  package func cancelQuoteUpdate() { quoteTask?.cancel() }

  package func updateQuotesAfterOpening() {
    guard let model, model.databaseReady else { return }
    let active = model.document.securities.filter { $0.retired != true }
    let eligible = active.filter { hasQuoteSource($0) }
    guard !eligible.isEmpty else {
      quoteSecurityIDs = Set(active.map(\.id))
      quoteWarnings = quoteFreshnessWarnings(policy == .phone ? active : model.document.securities,
        asOf: quoteDownloads.today())
      return
    }
    updateQuotes(eligible, mode: .both, automatic: true)
  }

  package func updateQuotes(_ securities: [Security], mode: QuoteUpdateMode, automatic: Bool = false) {
    guard let model, model.databaseReady, !quoteUpdating else { return }
    guard !securities.isEmpty else {
      model.error = L10n.text("None of the selected securities has a matching quote source.")
      return
    }
    let expected = DocumentStamp(model)
    let today = quoteDownloads.today()
    quoteUpdating = true
    quoteProgress = 0
    quoteTotal = securities.count
    quoteWarnings = []
    quoteStatus = nil
    quoteSecurityIDs = Set((automatic ? model.document.securities : securities).map(\.id))
    quoteTask = Task {
      defer {
        if model.documentIdentity == expected.identity {
          quoteUpdating = false
          if Task.isCancelled && policy == .desktop {
            quoteWarnings = quoteFreshnessWarnings(model.document.securities, asOf: today)
          }
        }
      }
      do {
        let batch = try await QuoteUpdateBatch.download(
          securities, mode: mode, asOf: today, using: quoteDownloads, ppAuthentication: ppAuthentication,
          isCurrent: { model.documentIdentity == expected.identity }, didFinish: { quoteProgress += 1 })
        try Task.checkCancellation()
        guard model.documentIdentity == expected.identity else { return }
        guard DocumentStamp(model) == expected else {
          quoteWarnings = [L10n.text("The portfolio changed during quote retrieval. Please retry the update.")]
          return
        }
        let merged = batch.merged(into: model.document, asOf: today)
        var warnings = merged.warnings
        var saved = true
        if merged.accepted.isEmpty {
          quoteStatus = L10n.text("No new quotes saved")
          if policy == .desktop && !automatic && !warnings.isEmpty {
            model.error = warnings.prefix(12).joined(separator: "\n")
          }
        } else {
          let message = L10n.text("Quotes saved for %3$@ securities: %1$@ historical, %2$@ latest",
            String(merged.historyCount), String(merged.latestCount), String(merged.accepted.count))
          saved = model.saveDocument(merged.document, description: message, statusMessage: message)
          if saved { quoteStatus = message }
          else { warnings.append(L10n.text("The downloaded quotes could not be saved. Please retry the update.")) }
        }
        if policy == .desktop, let quoteStatus { model.status = quoteStatus }
        let selectedIDs = Set(securities.map(\.id))
        let freshness = policy == .desktop || automatic ? model.document.securities
          : model.document.securities.filter { selectedIDs.contains($0.id) }
        quoteWarnings = warnings + quoteFreshnessWarnings(freshness, asOf: today)
        marketDataActivity.quotes.finish(at: Date(), succeeded: saved && warnings.isEmpty,
          changed: saved && !merged.accepted.isEmpty)
        saveMarketDataActivity()
      } catch {
        guard model.documentIdentity == expected.identity else { return }
        quoteStatus = L10n.text("Quote retrieval canceled")
        if policy == .desktop { model.status = quoteStatus ?? "" }
      }
    }
  }

  package func saveMarketDataActivity() { persistActivity(marketDataActivity) }
  package func cancelDividendUpdate() { dividendTask?.cancel() }

  package func updateDividends(securityIds: Set<String>? = nil) {
    guard let model, model.databaseReady, !dividendUpdating else { return }
    let securities = model.document.securities.filter {
      (securityIds?.contains($0.id) ?? ($0.retired != true)) && canRequestDividendEvents(for: $0)
    }
    guard !securities.isEmpty else {
      model.error = L10n.text("None of the selected securities has a valid ISIN.")
      return
    }
    let key: String
    do {
      guard let saved = try dividendDownloads.readKey(), !saved.isEmpty else {
        model.error = L10n.text("Enter a DivvyDiary API key in Settings.")
        return
      }
      key = saved
    } catch { model.error = error.localizedDescription; return }
    let identity = model.documentIdentity
    dividendUpdating = true
    dividendProgress = 0
    dividendTotal = securities.count
    dividendWarnings = []
    dividendStatus = nil
    dividendTask = Task {
      defer { if model.documentIdentity == identity { dividendUpdating = false } }
      do {
        let batch = try await DividendUpdateBatch.download(
          securities, key: key, using: dividendDownloads,
          isCurrent: { model.documentIdentity == identity }, didFinish: { dividendProgress += 1 })
        try Task.checkCancellation()
        guard model.documentIdentity == identity else { return }
        let expected = DocumentStamp(model)
        let merged = batch.merged(into: model.document)
        dividendWarnings = merged.warnings
        guard merged.accepted > 0 else {
          dividendStatus = L10n.text("No dividend events changed")
          if policy == .desktop {
            model.status = dividendStatus ?? ""
            if !merged.warnings.isEmpty { model.error = merged.warnings.prefix(12).joined(separator: "\n") }
          }
          return
        }
        let candidate = merged.document
        if let beforeDividendValidation { await beforeDividendValidation() }
        try await calculateReport { try validatePortfolioXMLMutation(candidate) }
        try Task.checkCancellation()
        guard model.documentIdentity == identity else { return }
        guard DocumentStamp(model) == expected else {
          model.error = L10n.text("The portfolio changed during validation. Please retrieve the dividend events again.")
          return
        }
        if model.saveDocument(candidate, description: merged.status, statusMessage: merged.status) {
          dividendStatus = merged.status
        }
      } catch is CancellationError {
        if model.documentIdentity == identity {
          dividendStatus = L10n.text("Dividend retrieval canceled")
          if policy == .desktop { model.status = dividendStatus ?? "" }
        }
      } catch {
        if model.documentIdentity == identity { model.error = error.localizedDescription }
      }
    }
  }

  @discardableResult package func saveQuoteAPIKey(_ key: String, provider: QuoteAPIProvider) -> Bool {
    do {
      try QuoteAPIKeyStore.save(key, for: provider)
      configuredQuoteProviders = Set(QuoteAPIProvider.allCases.filter(QuoteAPIKeyStore.contains).map(\.rawValue))
      model?.status = key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? L10n.text("API key for %@ removed", provider.title) : L10n.text("API key for %@ saved", provider.title)
      return true
    } catch { model?.error = error.localizedDescription; return false }
  }
}
