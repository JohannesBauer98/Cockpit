import MarketDataState
import AppContracts
import AppInterface
import AppKit
import Combine
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import UniformTypeIdentifiers

@MainActor final class MarketDataCoordinator: ObservableObject {
  weak var model: FeatureModel?
  @Published var marketDataActivity = MarketDataActivity()
  @Published var quoteNotices: [QuoteWarning] = []
  @Published var quoteUpdating = false
  @Published var quoteProgress = 0
  @Published var quoteTotal = 0
  @Published var configuredQuoteProviders: Set<String> = []
  var quoteTask: Task<Void, Never>?
  @Published var dividendUpdating = false
  @Published var dividendProgress = 0
  @Published var dividendTotal = 0
  @Published var dividendWarnings: [String] = []
  var dividendTask: Task<Void, Never>?
  var exchangeRateTask: Task<Void, Never>?
  @Published var exchangeRatesUpdating = false
  let ppAuthentication: PPAuthentication
  private let quoteDownloads: QuoteDownloads
  init(authentication: PPAuthentication, quoteDownloads: QuoteDownloads = QuoteDownloads()) {
    self.ppAuthentication = authentication
    self.quoteDownloads = quoteDownloads
  }
  private var activeDatabaseURL: URL? {
    model?.activeDatabaseURL
  }
  private var dataDirectory: URL {
    model?.dataDirectory ?? FileManager.default.temporaryDirectory
  }
  private var databaseReady: Bool {
    model?.databaseReady ?? false
  }
  private var document: PortfolioDocument {
    get { model?.document ?? PortfolioDocument() }
    set { model?.document = newValue }
  }
  var quoteWarnings: [String] {
    get { visibleQuoteWarnings(quoteNotices, for: document.securities) }
    set { quoteNotices = newValue.map { QuoteWarning($0) } }
  }
  private var documentIdentity: UUID {
    model?.documentIdentity ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
  }
  private var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  private var history: [HistoryEntry] {
    get { model?.history ?? [] }
    set { model?.history = newValue }
  }
  private var revision: Int64 {
    model?.documentRevision ?? 0
  }
  private var selection: AppSection {
    get { model?.selection ?? .overview }
    set { model?.selection = newValue }
  }
  private var status: String {
    get { model?.status ?? "" }
    set { model?.status = newValue }
  }
  func cancelDocumentWork() {
    quoteTask?.cancel()
    quoteTask = nil
    quoteUpdating = false
    quoteNotices = []
    quoteProgress = 0
    quoteTotal = 0
    marketDataActivity = MarketDataActivity()
    dividendTask?.cancel()
    dividendTask = nil
    dividendUpdating = false
    dividendWarnings = []
    dividendProgress = 0
    dividendTotal = 0
    exchangeRateTask?.cancel()
    exchangeRateTask = nil
    exchangeRatesUpdating = false

  }
  func updateExchangeRates() {
    guard databaseReady, !exchangeRatesUpdating else { return }
    let identity = documentIdentity
    exchangeRatesUpdating = true
    exchangeRateTask = Task {
      defer { if identity == documentIdentity { exchangeRatesUpdating = false } }
      do {
        let rates = try await downloadECBRates()
        if quoteUpdating { await quoteTask?.value }
        guard !Task.isCancelled, identity == documentIdentity else { return }
        let additions = missingExchangeRates(rates, from: document.exchangeRates)
        var saved = true
        if !additions.isEmpty {
          let message = L10n.text("Exchange rates updated")
          saved = await model?.updateDocumentInBackground(message, statusMessage: message) { document in
            document.exchangeRates = (document.exchangeRates ?? []) + additions
          } ?? false
        }
        guard identity == documentIdentity else { return }
        marketDataActivity.exchangeRates.finish(
          at: Date(), succeeded: saved, changed: saved && !additions.isEmpty)
        saveMarketDataActivity()
      } catch {
        guard !Task.isCancelled, identity == documentIdentity else { return }
        marketDataActivity.exchangeRates.finish(at: Date(), succeeded: false, changed: false)
        saveMarketDataActivity()
        self.error = error.localizedDescription
      }
    }
  }
  func updateQuotes(securityId: String, mode: QuoteUpdateMode = .both) {
    startQuoteUpdate(document.securities.filter { $0.id == securityId && !$0.skipsQuoteUpdates }, mode: mode)
  }
  func updateQuotes(securityIds: Set<String>, mode: QuoteUpdateMode = .both) {
    // Explicit selection can include retired securities, like PP's table action.
    startQuoteUpdate(
      document.securities.filter {
        securityIds.contains($0.id)
          && hasQuoteSource($0, mode: mode)
      }, mode: mode)
  }
  func updateAllQuotes() { updateAllQuotes(mode: .both) }
  func updateAllQuotes(mode: QuoteUpdateMode) {
    startQuoteUpdate(
      document.securities.filter {
        $0.retired != true
          && hasQuoteSource($0, mode: mode)
      }, mode: mode)
  }
  func cancelQuoteUpdate() { quoteTask?.cancel() }
  /// Opening a database is the trigger; ordinary reloads and recalculations do not fetch again.
  func updateQuotesAfterOpening() {
    let securities = document.securities.filter {
      $0.retired != true && hasQuoteSource($0)
    }
    guard !securities.isEmpty else {
      quoteNotices = quoteFreshnessWarnings(document.securities, asOf: quoteDownloads.today())
      return
    }
    startQuoteUpdate(securities, mode: .both, automatic: true)
  }

  private func startQuoteUpdate(_ securities: [Security], mode: QuoteUpdateMode,
    automatic: Bool = false)
  {
    guard databaseReady, !quoteUpdating else { return }
    guard !securities.isEmpty else {
      error = L10n.text("None of the selected securities has a matching quote source.")
      return
    }
    quoteUpdating = true
    quoteProgress = 0
    quoteTotal = securities.count
    quoteNotices = []
    let identity = documentIdentity
    let requestRevision = revision
    let today = quoteDownloads.today()
    let interrupted = QuoteWarning(
      L10n.text("The portfolio changed during quote retrieval. Please retry the update."),
      securityIDs: Set(securities.map(\.id)))
    quoteTask = Task {
      defer {
        if identity == documentIdentity {
          quoteUpdating = false
          if Task.isCancelled {
            quoteNotices = quoteFreshnessWarnings(document.securities, asOf: today)
          }
        }
      }
      let batch: QuoteUpdateBatch
      do {
        batch = try await QuoteUpdateBatch.download(
          securities, mode: mode, asOf: today, using: quoteDownloads, ppAuthentication: ppAuthentication,
          automatic: automatic,
          isCurrent: { identity == documentIdentity && revision == requestRevision },
          didFinish: { quoteProgress += 1 })
      } catch {
        if identity == documentIdentity {
          if !Task.isCancelled && revision != requestRevision { quoteNotices = [interrupted] }
          else { status = L10n.text("Quote retrieval canceled") }
        }
        return
      }
      guard !Task.isCancelled, identity == documentIdentity else { return }
      guard revision == requestRevision else {
        quoteNotices = [interrupted]
        return
      }
      let input = document
      let merged = await Task.detached(priority: .userInitiated) { batch.merged(into: input, asOf: today) }.value
      guard !Task.isCancelled, identity == documentIdentity else { return }
      guard revision == requestRevision else {
        quoteNotices = [interrupted]
        return
      }
      let (accepted, historyCount, latestCount) = (merged.accepted, merged.historyCount, merged.latestCount)
      var messages = merged.warnings
      var saved = true
      if !accepted.isEmpty {
        saved = await model?.saveDocumentInBackground(
          merged.document,
          description:
            "\(historyCount) historische und \(latestCount) aktuelle Kurse für \(accepted.count) Wertpapiere übernommen",
          statusMessage: L10n.text(
            "Quotes saved for %3$@ securities: %1$@ historical, %2$@ latest",
            String(historyCount), String(latestCount), String(accepted.count)),
          expected: DocumentStamp(identity: identity, revision: requestRevision)
        ) ?? false
        guard identity == documentIdentity else { return }
        if !saved {
          messages.append(QuoteWarning(
            L10n.text("The downloaded quotes could not be saved. Please retry the update."), securityIDs: accepted))
        }
      } else {
        status = L10n.text("No new quotes saved")
        if !automatic && !messages.isEmpty { error = messages.prefix(12).map(\.message).joined(separator: "\n") }
      }
      quoteNotices = messages + quoteFreshnessWarnings(document.securities, asOf: today)
      marketDataActivity.quotes.finish(
        at: Date(), succeeded: saved && messages.isEmpty,
        changed: saved && !accepted.isEmpty, failedSecurityIDs: Set(messages.flatMap(\.securityIDs)))
      saveMarketDataActivity()
    }
  }
  func saveMarketDataActivity() {
    guard let activeDatabaseURL else { return }
    // The current session retains accurate times even if local metadata cannot be saved.
    try? marketDataActivity.save(database: activeDatabaseURL, directory: dataDirectory)
  }
  func cancelDividendUpdate() { dividendTask?.cancel() }
  func updateDividends(securityIds: Set<String>? = nil) {
    guard databaseReady, !dividendUpdating else { return }
    let securities = document.securities.filter { security in
      (securityIds.map { $0.contains(security.id) } ?? (security.retired != true))
        && canRequestDividendEvents(for: security)
    }
    guard !securities.isEmpty else {
      error = L10n.text("None of the selected securities has a valid ISIN.")
      return
    }
    let key: String
    do {
      guard let savedKey = try QuoteAPIKeyStore.read(.divvyDiary), !savedKey.isEmpty else {
        error = L10n.text("Enter a DivvyDiary API key in Settings.")
        return
      }
      key = savedKey
    } catch {
      self.error = error.localizedDescription
      return
    }
    dividendUpdating = true
    dividendProgress = 0
    dividendTotal = securities.count
    dividendWarnings = []
    let identity = documentIdentity
    dividendTask = Task {
      defer { if identity == documentIdentity { dividendUpdating = false } }
      let batch: DividendUpdateBatch
      do {
        batch = try await DividendUpdateBatch.download(securities, key: key, using: DividendDownloads(),
          isCurrent: { identity == documentIdentity }, didFinish: { dividendProgress += 1 })
      } catch {
        if identity == documentIdentity { status = L10n.text("Dividend retrieval canceled") }
        return
      }
      let expectedRevision = revision
      let input = document
      let merged = await Task.detached(priority: .userInitiated) { batch.merged(into: input) }.value
      guard !Task.isCancelled, identity == documentIdentity else { return }
      dividendWarnings = merged.warnings
      guard merged.accepted > 0 else {
        status = L10n.text("No dividend events changed")
        if !merged.warnings.isEmpty { error = merged.warnings.prefix(12).joined(separator: "\n") }
        return
      }
      // Export validation protects existing XML references and unknown event metadata before saving.
      let candidate = merged.document
      let worker = Task.detached(priority: .userInitiated) {
        try validatePortfolioXMLMutation(candidate)
      }
      do {
        try await withTaskCancellationHandler {
          try await worker.value
        } onCancel: {
          worker.cancel()
        }
        guard identity == documentIdentity else { return }
        guard !Task.isCancelled else {
          status = L10n.text("Dividend retrieval canceled")
          return
        }
        guard expectedRevision == revision else {
          error = L10n.text(
            "The portfolio changed during validation. Please retrieve the dividend events again."
          )
          return
        }
        await model?.saveDocumentInBackground(
          candidate,
          description:
            "Dividendenereignisse für \(merged.accepted) Wertpapiere aktualisiert (\(merged.added) ergänzt, \(merged.removed) entfernt)",
          statusMessage: merged.status, expected: DocumentStamp(identity: identity, revision: expectedRevision)
        )
      } catch {
        guard identity == documentIdentity else { return }
        if Task.isCancelled {
          status = L10n.text("Dividend retrieval canceled")
        } else {
          self.error = error.localizedDescription
        }
      }
    }
  }
  @discardableResult func saveQuoteAPIKey(_ key: String, provider: QuoteAPIProvider) -> Bool {
    do {
      try QuoteAPIKeyStore.save(key, for: provider)
      configuredQuoteProviders = Set(
        QuoteAPIProvider.allCases.filter(QuoteAPIKeyStore.contains).map(\.rawValue))
      status =
        key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? L10n.text("API key for %@ removed", provider.title)
        : L10n.text("API key for %@ saved", provider.title)
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
}
