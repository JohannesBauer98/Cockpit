import AppContracts
import Foundation
import PortfolioCore
import PortfolioMarketData

package func hasQuoteSource(_ security: Security, mode: QuoteUpdateMode = .both) -> Bool {
  guard !security.skipsQuoteUpdates else { return false }
  return (mode != .latest && (security.feed ?? "MANUAL") != "MANUAL")
    || (mode != .historical && canRequestLatestQuote(for: security))
}

// Opening imported XML or SQLite must not contact addresses supplied by the file.
// A manual update is the explicit trust action for these configurable providers.
private let manualTrustQuoteFeeds: Set<String> = ["GENERIC_HTML_TABLE", "GENERIC-JSON"]

package func canAutomaticallyDownloadQuotes(for security: Security, latest: Bool) -> Bool {
  let feed = latest ? latestQuoteFeed(for: security) : (security.feed ?? "MANUAL")
  return !manualTrustQuoteFeeds.contains(feed)
}

private func downloadWarning(_ message: String, for security: Security, latest: Bool = false) -> QuoteWarning {
  let identity = quoteWarningIdentity(security, latest: latest)
  let text = latest ? L10n.text("%@, latest quote: %@", identity, message)
    : L10n.text("%@, historical quotes: %@", identity, message)
  return QuoteWarning(text, securityIDs: [security.id])
}

package struct QuoteUpdateBatch: Sendable {
  private let histories: [(Security, QuoteResult)]
  private let latestQuotes: [(Security, LatestQuote)]
  private let warnings: [QuoteWarning]

  @MainActor package static func download(
    _ securities: [Security], mode: QuoteUpdateMode, asOf today: String,
    using quoteDownloads: QuoteDownloads, ppAuthentication: PPAuthentication,
    automatic: Bool, isCurrent: () -> Bool, didFinish: () -> Void
  ) async throws -> Self {
    func checkCurrent() throws {
      try Task.checkCancellation()
      guard isCurrent() else { throw CancellationError() }
    }

    var histories: [(Security, QuoteResult)] = []
    var latestQuotes: [(Security, LatestQuote)] = []
    var messages: [QuoteWarning] = []
    var currencyIssues = QuoteCurrencyIssues()
    var skippedAutomaticSources: Set<String> = []
    func shouldDownload(_ security: Security, latest: Bool) -> Bool {
      guard automatic, !canAutomaticallyDownloadQuotes(for: security, latest: latest) else {
        return true
      }
      if skippedAutomaticSources.insert(security.id).inserted {
        messages.append(QuoteWarning(L10n.text(
          "%@: Custom quote sources are not retrieved automatically. Review the configured address, then update quotes manually.",
          quoteWarningIdentity(security, latest: latest)), securityIDs: [security.id]))
      }
      return false
    }
    func access(for security: Security) async throws -> (String?, String?) {
      let token =
        security.feed == "PP" && ppQuoteRequiresAuthentication(security.ticker ?? "")
        ? try await ppAuthentication.apiAccessToken() : nil
      let key = try QuoteAPIProvider(rawValue: security.feed ?? "").flatMap {
        try QuoteAPIKeyStore.read($0)
      }
      return (token, key)
    }
    for security in securities where !security.skipsQuoteUpdates {
      try checkCurrent()
      if mode != .latest && (security.feed ?? "MANUAL") != "MANUAL"
        && shouldDownload(security, latest: false)
      {
        do {
          let (token, key) = try await access(for: security)
          try checkCurrent()
          let start = mode == .historical
            ? min("2000-01-01", security.prices.map(\.date).min() ?? "2000-01-01")
            : quoteHistoryStart(for: security, asOf: today)
          let result = try await quoteDownloads.historical(
            security, start, token, key)
          histories.append((security, result))
          messages += result.warnings.map { downloadWarning($0, for: security) }
        } catch is CancellationError {
          throw CancellationError()
        } catch let conflict as QuoteCurrencyConflict {
          currencyIssues.append(conflict, security: security, latest: false)
        } catch {
          messages.append(downloadWarning(error.localizedDescription, for: security))
        }
      }
      try checkCurrent()
      if mode != .historical && canRequestLatestQuote(for: security)
        && shouldDownload(security, latest: true)
      {
        do {
          let configured = configuredLatestSecurity(for: security)
          let (token, key) = try await access(for: configured)
          try checkCurrent()
          if let result = try await quoteDownloads.latest(security, token, key)
          {
            latestQuotes.append((security, result))
            messages += result.warnings.map { downloadWarning($0, for: security, latest: true) }
          }
        } catch is CancellationError {
          throw CancellationError()
        } catch let conflict as QuoteCurrencyConflict {
          currencyIssues.append(conflict, security: security, latest: true)
        } catch {
          messages.append(downloadWarning(error.localizedDescription, for: security, latest: true))
        }
      }
      try checkCurrent()
      didFinish()
    }
    return Self(histories: histories, latestQuotes: latestQuotes,
      warnings: messages + currencyIssues.warnings)
  }

  package struct Merge: Sendable {
    package let document: PortfolioDocument
    package let accepted: Set<String>
    package let historyCount: Int
    package let latestCount: Int
    package let warnings: [QuoteWarning]
  }

  package func merged(into document: PortfolioDocument, asOf today: String) -> Merge {
    var messages = warnings
    var updated = document
    var accepted: Set<String> = []
    var historyCount = 0
    var latestCount = 0
    // Live data can change intraday, but never replaces a stored daily point.
    for (security, result) in latestQuotes {
      do {
        guard let index = updated.securities.firstIndex(where: { $0.id == security.id }) else {
          throw MarketDataError.invalid(L10n.text("The security has been removed."))
        }
        let date = result.price.date
        guard date <= today, updated.securities[index].latest.map({ date >= $0.date }) != false
        else { continue }
        if try mergeDownloadedLatestQuote(
          result, snapshot: security, into: &updated.securities[index])
        {
          accepted.insert(security.id)
          latestCount += 1
        }
      } catch {
        messages.append(downloadWarning(error.localizedDescription, for: security, latest: true))
      }
    }
    for (security, result) in histories where !result.prices.isEmpty {
      do {
        guard let index = updated.securities.firstIndex(where: { $0.id == security.id }) else {
          throw MarketDataError.invalid(L10n.text("The security has been removed."))
        }
        let before = updated.securities[index].prices.count
        try mergeDownloadedQuotes(
          result, snapshot: security, into: &updated.securities[index], today: today,
          missingCompletedDaysOnly: true)
        let added = updated.securities[index].prices.count - before
        if added > 0 {
          accepted.insert(security.id)
          historyCount += added
        }
      } catch is QuoteHistoryBasisConflict {
        messages.append(downloadWarning(
          L10n.text("The provider changed the basis of its historical quotes. Existing quotes were kept; review the series before adding quotes."),
          for: security))
      } catch {
        messages.append(downloadWarning(error.localizedDescription, for: security))
      }
    }
    return Merge(document: updated, accepted: accepted, historyCount: historyCount,
      latestCount: latestCount, warnings: messages)
  }
}
