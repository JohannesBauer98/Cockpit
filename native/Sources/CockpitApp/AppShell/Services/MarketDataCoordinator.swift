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
  @Published var quoteWarnings: [String] = []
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
  @discardableResult func saveDocument(
    _ updated: PortfolioDocument, description: String = "Änderung", statusMessage: String? = nil
  ) -> Bool {
    model?.saveDocument(updated, description: description, statusMessage: statusMessage) ?? false
  }
  @discardableResult func updateDocument(
    _ description: String = "Änderung", statusMessage: String? = nil,
    _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool { model?.updateDocument(description, statusMessage: statusMessage, edit) ?? false }
  func cancelDocumentWork() {
    quoteTask?.cancel()
    quoteTask = nil
    quoteUpdating = false
    quoteWarnings = []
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
        guard !Task.isCancelled, identity == documentIdentity else { return }
        let changed = document.exchangeRates != rates
        let saved = updateDocument("EZB-Wechselkurse aktualisiert") { document in
          document.exchangeRates = rates
        }
        marketDataActivity.exchangeRates.finish(
          at: Date(), succeeded: saved, changed: saved && changed)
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
    startQuoteUpdate(document.securities.filter { $0.id == securityId }, mode: mode)
  }
  func updateQuotes(securityIds: Set<String>, mode: QuoteUpdateMode = .both) {
    // Explicit selection can include retired securities, like PP's table action.
    startQuoteUpdate(
      document.securities.filter {
        securityIds.contains($0.id)
          && ((mode != .latest && ($0.feed ?? "MANUAL") != "MANUAL")
            || (mode != .historical && canRequestLatestQuote(for: $0)))
      }, mode: mode)
  }
  func updateAllQuotes() { updateAllQuotes(mode: .both) }
  func updateAllQuotes(mode: QuoteUpdateMode) {
    startQuoteUpdate(
      document.securities.filter {
        $0.retired != true
          && ((mode != .latest && ($0.feed ?? "MANUAL") != "MANUAL")
            || (mode != .historical && canRequestLatestQuote(for: $0)))
      }, mode: mode)
  }
  func cancelQuoteUpdate() { quoteTask?.cancel() }
  /// Opening a database is the trigger; ordinary reloads and recalculations do not fetch again.
  func updateQuotesAfterOpening() {
    let securities = document.securities.filter {
      $0.retired != true
        && (($0.feed ?? "MANUAL") != "MANUAL" || canRequestLatestQuote(for: $0))
    }
    guard !securities.isEmpty else {
      quoteWarnings = quoteFreshnessWarnings(document.securities, asOf: quoteDownloads.today())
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
    quoteWarnings = []
    let identity = documentIdentity
    let requestRevision = revision
    let today = quoteDownloads.today()
    quoteTask = Task {
      defer {
        if identity == documentIdentity {
          quoteUpdating = false
          if Task.isCancelled {
            quoteWarnings = quoteFreshnessWarnings(document.securities, asOf: today)
          }
        }
      }
      var histories: [(Security, QuoteResult)] = []
      var latestQuotes: [(Security, LatestQuote)] = []
      var messages: [String] = []
      var currencyIssues = QuoteCurrencyIssues()
      @MainActor func access(for security: Security) async throws -> (String?, String?) {
        let token =
          security.feed == "PP" && ppQuoteRequiresAuthentication(security.ticker ?? "")
          ? try await ppAuthentication.apiAccessToken() : nil
        let key = try QuoteAPIProvider(rawValue: security.feed ?? "").flatMap {
          try QuoteAPIKeyStore.read($0)
        }
        return (token, key)
      }
      for security in securities {
        if mode != .latest && (security.feed ?? "MANUAL") != "MANUAL" {
          do {
            try Task.checkCancellation()
            let (token, key) = try await access(for: security)
            let result = try await quoteDownloads.historical(
              security, quoteHistoryStart(for: security, asOf: today), token, key)
            histories.append((security, result))
            messages += result.warnings.map {
              L10n.text("%@, historical quotes: %@", quoteWarningIdentity(security), $0)
            }
          } catch is CancellationError {
            if identity == documentIdentity { status = L10n.text("Quote retrieval canceled") }
            return
          } catch let conflict as QuoteCurrencyConflict {
            currencyIssues.append(conflict, security: security, latest: false)
          } catch {
            messages.append(
              L10n.text("%@, historical quotes: %@", quoteWarningIdentity(security), error.localizedDescription))
          }
        }
        guard !Task.isCancelled, identity == documentIdentity else { return }
        if mode != .historical && canRequestLatestQuote(for: security) {
          do {
            let configured = configuredLatestSecurity(for: security)
            let (token, key) = try await access(for: configured)
            if let result = try await quoteDownloads.latest(security, token, key)
            {
              latestQuotes.append((security, result))
              messages += result.warnings.map {
                L10n.text("%@, latest quote: %@", quoteWarningIdentity(security, latest: true), $0)
              }
            }
          } catch is CancellationError {
            if identity == documentIdentity { status = L10n.text("Quote retrieval canceled") }
            return
          } catch let conflict as QuoteCurrencyConflict {
            currencyIssues.append(conflict, security: security, latest: true)
          } catch {
            messages.append(
              L10n.text("%@, latest quote: %@", quoteWarningIdentity(security, latest: true), error.localizedDescription))
          }
        }
        guard identity == documentIdentity else { return }
        quoteProgress += 1
      }
      guard identity == documentIdentity else { return }
      guard !Task.isCancelled else {
        status = L10n.text("Quote retrieval canceled")
        return
      }
      guard revision == requestRevision else {
        quoteWarnings = [L10n.text(
          "The portfolio changed during quote retrieval. Please retry the update.")]
        return
      }
      messages += currencyIssues.messages
      var updated = document
      var accepted: Set<String> = []
      var historyCount = 0
      var latestCount = 0
      // Merge latest first: an index-history basis migration can change its own
      // source identity. Neither path overwrites the other price collection.
      for (security, result) in latestQuotes {
        do {
          guard let index = updated.securities.firstIndex(where: { $0.id == security.id }) else {
            throw MarketDataError.invalid(L10n.text("The security has been removed."))
          }
          if try mergeDownloadedLatestQuote(
            result, snapshot: security, into: &updated.securities[index])
          {
            accepted.insert(security.id)
            latestCount += 1
          }
        } catch {
          messages.append(L10n.text(
            "%@, latest quote: %@", quoteWarningIdentity(security, latest: true), error.localizedDescription))
        }
      }
      for (security, result) in histories where !result.prices.isEmpty {
        do {
          guard let index = updated.securities.firstIndex(where: { $0.id == security.id }) else {
            throw MarketDataError.invalid(L10n.text("The security has been removed."))
          }
          let previous = updated.securities[index]
          try mergeDownloadedQuotes(result, snapshot: security, into: &updated.securities[index], today: today)
          if previous != updated.securities[index] {
            accepted.insert(security.id)
            historyCount += result.prices.count
          }
        } catch {
          messages.append(L10n.text(
            "%@, historical quotes: %@", quoteWarningIdentity(security), error.localizedDescription))
        }
      }
      var saved = true
      if !accepted.isEmpty {
        saved = saveDocument(
          updated,
          description:
            "\(historyCount) historische und \(latestCount) aktuelle Kurse für \(accepted.count) Wertpapiere übernommen",
          statusMessage: L10n.text(
            "Quotes saved for %3$@ securities: %1$@ historical, %2$@ latest",
            String(historyCount), String(latestCount), String(accepted.count))
        )
        if !saved { messages.append(L10n.text("The downloaded quotes could not be saved. Please retry the update.")) }
      } else {
        status = L10n.text("No new quotes saved")
        if !automatic && !messages.isEmpty { error = messages.prefix(12).joined(separator: "\n") }
      }
      quoteWarnings = messages + quoteFreshnessWarnings(document.securities, asOf: today)
      marketDataActivity.quotes.finish(
        at: Date(), succeeded: saved && messages.isEmpty,
        changed: saved && !accepted.isEmpty)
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
      var downloads: [(Security, [SecurityEvent])] = []
      var messages: [String] = []
      for security in securities {
        do {
          try Task.checkCancellation()
          let events = try await downloadDivvyDiaryDividends(for: security, apiKey: key)
          downloads.append((security, events))
        } catch is CancellationError {
          if identity == documentIdentity { status = L10n.text("Dividend retrieval canceled") }
          return
        } catch { messages.append("\(security.name): \(error.localizedDescription)") }
        guard identity == documentIdentity else { return }
        dividendProgress += 1
      }
      guard identity == documentIdentity else { return }
      guard !Task.isCancelled else {
        status = L10n.text("Dividend retrieval canceled")
        return
      }
      var updated = document
      var accepted = 0
      var added = 0
      var removed = 0
      for (snapshot, events) in downloads {
        do {
          guard let index = updated.securities.firstIndex(where: { $0.id == snapshot.id }) else {
            throw MarketDataError.invalid(L10n.text("The security has been removed."))
          }
          let result = try mergeDownloadedDividendEvents(
            events, snapshot: snapshot, into: &updated.securities[index])
          if result.changed {
            accepted += 1
            added += result.added
            removed += result.removed
          }
        } catch { messages.append("\(snapshot.name): \(error.localizedDescription)") }
      }
      dividendWarnings = messages
      guard accepted > 0 else {
        status = L10n.text("No dividend events changed")
        if !messages.isEmpty { error = messages.prefix(12).joined(separator: "\n") }
        return
      }
      // Export validation protects existing XML references and unknown event metadata before saving.
      let candidate = updated
      let expectedRevision = revision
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
        saveDocument(
          candidate,
          description:
            "Dividendenereignisse für \(accepted) Wertpapiere aktualisiert (\(added) ergänzt, \(removed) entfernt)",
          statusMessage: L10n.text(
            "Dividend events updated for %@ securities (%@ added, %@ removed)",
            String(accepted), String(added), String(removed))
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
