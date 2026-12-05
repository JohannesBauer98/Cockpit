import AppContracts
import Foundation
import PortfolioCore
import PortfolioMarketData

/// The app owns the opening trigger and freshness policy. Providers and PP's merge
/// rules stay in PortfolioMarketData. Injected downloads keep checks offline.
@MainActor package struct QuoteDownloads {
  package init() {}
  package var historical: @MainActor (Security, String, String?, String?) async throws -> QuoteResult = {
    try await downloadQuotes(for: $0, from: $1, ppAccessToken: $2, apiKey: $3)
  }
  package var latest: @MainActor (Security, String?, String?) async throws -> LatestQuote? = {
    try await downloadLatestQuote(for: $0, ppAccessToken: $1, apiKey: $2)
  }
  package var today: @MainActor () -> String = { ReportDate.day(Date()) }
}

private func quoteDateFormat() -> DateFormatter {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  return format
}

private func quoteDate(_ day: String, format: DateFormatter) -> Date? {
  guard let date = format.date(from: day), format.string(from: date) == day else { return nil }
  return date
}

/// Revisit four weeks to fill recent gaps, and catch up from an older last quote
/// after longer absences. An unchanged weekend response is a successful no-op.
package func quoteHistoryStart(for security: Security, asOf today: String) -> String {
  let format = quoteDateFormat()
  let last = security.prices.map(\.date).filter { $0 <= today }.sorted(by: >)
    .first { quoteDate($0, format: format) != nil }
  guard let last, let date = quoteDate(today, format: format) else { return "2000-01-01" }
  let overlap = format.string(from: date.addingTimeInterval(-28 * 86400))
  return min(last, overlap)
}

/// Keep the first stored observation for each day and currency pair, including
/// rates from other sources or dates the provider no longer returns.
package func missingExchangeRates(_ downloaded: [ExchangeRate], from existing: [ExchangeRate]?)
  -> [ExchangeRate]
{
  struct Key: Hashable {
    let date: String
    let base: String
    let currency: String
    init(_ rate: ExchangeRate) {
      date = rate.date
      base = rate.baseCurrency.uppercased()
      currency = rate.currency.uppercased()
    }
  }
  var seen = Set((existing ?? []).map(Key.init))
  return downloaded.filter { seen.insert(Key($0)).inserted }
}

/// Include the identifiers of the actual listing used for this request. Latest
/// quotes can use a different ticker from the historical source.
package func quoteWarningIdentity(_ security: Security, latest: Bool = false) -> String {
  let listing = latest ? configuredLatestSecurity(for: security) : security
  func nonempty(_ value: String?) -> String? {
    let value = value?.trimmingCharacters(in: .whitespacesAndNewlines)
    return value?.isEmpty == false ? value : nil
  }
  var identifiers: [String] = []
  if let isin = nonempty(security.isin) {
    identifiers.append("ISIN: \(isin)")
  } else if let wkn = nonempty(security.wkn) {
    identifiers.append("WKN: \(wkn)")
  }
  if let ticker = nonempty(listing.ticker) {
    identifiers.append("\(L10n.text("Ticker")): \(ticker)")
  }
  if identifiers.isEmpty { identifiers.append("ID: \(security.id)") }
  identifiers.append("\(L10n.text("Currency")): \(security.currency)")
  return "\(security.name) (\(identifiers.joined(separator: " · ")))"
}

package struct QuoteWarning: Sendable {
  package let message: String
  package let securityIDs: Set<String>

  package init(_ message: String, securityIDs: Set<String> = []) {
    self.message = message
    self.securityIDs = securityIDs
  }
}

package func visibleQuoteWarnings(_ warnings: [QuoteWarning], for securities: [Security]) -> [String] {
  guard !warnings.isEmpty else { return [] }
  let excluded = Set(securities.lazy.filter(\.skipsQuoteUpdates).map(\.id))
  return warnings.compactMap { warning in
    warning.securityIDs.isEmpty || !warning.securityIDs.isSubset(of: excluded) ? warning.message : nil
  }
}

package func quoteRetrievalActivity(
  _ activity: MarketDataActivity.Retrieval, for securities: [Security]
) -> MarketDataActivity.Retrieval {
  guard activity.failed else { return activity }
  let excluded = Set(securities.lazy.filter(\.skipsQuoteUpdates).map(\.id))
  guard !excluded.isEmpty else { return activity }
  // Legacy failures lack security IDs. The next retrieval records their scope.
  var current = activity
  current.failed = activity.failedSecurityIDs.map { !$0.isSubset(of: excluded) } ?? false
  return current
}

/// Three calendar days are tolerated: Friday remains current through Monday.
/// This intentionally does not require a quote for every day or assume that a
/// successful HTTP response means the stored data is current.
package func quoteFreshnessWarnings(_ securities: [Security], asOf today: String) -> [QuoteWarning] {
  let format = quoteDateFormat()
  guard let now = quoteDate(today, format: format) else { return [] }
  // Portfolios often share thousands of historical dates across securities.
  // Parse each day once rather than constructing a formatter per observation.
  var dates: [String: Date] = [:]
  var invalidDates: Set<String> = []
  func parsedDate(_ day: String) -> Date? {
    if let date = dates[day] { return date }
    if invalidDates.contains(day) { return nil }
    guard let date = quoteDate(day, format: format) else {
      invalidDates.insert(day)
      return nil
    }
    dates[day] = date
    return date
  }
  var warnings: [QuoteWarning] = []
  for security in securities where security.retired != true && !security.skipsQuoteUpdates {
    let observations = security.prices + (security.latest.map { [$0] } ?? [])
    let valid = observations.filter { price in
      parsedDate(price.date) != nil && price.date <= today
        && Decimal(string: price.value).map { !$0.isNaN && $0 > 0 } == true
    }
    if valid.count != observations.count {
      warnings.append(QuoteWarning(L10n.text(
        "%@: quote data contains an invalid date or value. Please review the quote source.",
        quoteWarningIdentity(security)), securityIDs: [security.id]))
    }
    if let last = valid.map(\.date).max(), let date = parsedDate(last) {
      if now.timeIntervalSince(date) > 3 * 86400 {
        warnings.append(QuoteWarning(L10n.text(
          "%@: the last quote is from %@, more than three days ago. Please check the quote source or add missing quotes.",
          quoteWarningIdentity(security), last), securityIDs: [security.id]))
      }
    } else {
      warnings.append(QuoteWarning(L10n.text(
        "%@: no quote data is available. Please configure a quote source or add quotes.",
        quoteWarningIdentity(security)), securityIDs: [security.id]))
    }
  }
  return warnings
}

/// A currency conflict is one finding per security, actual listing and cause.
/// Keep the request scopes as data instead of grouping translated strings.
package struct QuoteCurrencyIssues {
  package init() {}
  private struct Issue {
    let security: Security
    let listing: Security
    let conflict: QuoteCurrencyConflict
    var historical: Bool
    var latest: Bool
  }
  private var issues: [Issue] = []

  package mutating func append(_ conflict: QuoteCurrencyConflict, security: Security, latest: Bool) {
    let listing = latest ? configuredLatestSecurity(for: security) : security
    if let index = issues.firstIndex(where: {
      $0.security.id == security.id && $0.listing.ticker == listing.ticker
        && $0.conflict == conflict
    }) {
      issues[index].historical = issues[index].historical || !latest
      issues[index].latest = issues[index].latest || latest
    } else {
      issues.append(Issue(security: security, listing: listing, conflict: conflict,
        historical: !latest, latest: latest))
    }
  }

  package var warnings: [QuoteWarning] {
    issues.map { issue in
      let scope = issue.historical && issue.latest
        ? L10n.text("Historical and latest quotes")
        : issue.historical ? L10n.text("Historical quotes") : L10n.text("Latest quote")
      let message = L10n.text("%@: %@ supplies %@, configured currency is %@. Affected: %@.",
        quoteWarningIdentity(issue.listing), issue.conflict.provider, issue.conflict.quoted,
        issue.conflict.expected, scope)
      return QuoteWarning(message, securityIDs: [issue.security.id])
    }
  }
}
