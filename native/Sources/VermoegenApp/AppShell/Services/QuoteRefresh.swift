import AppContracts
import Foundation
import PortfolioCore
import PortfolioMarketData

/// The app owns the opening trigger and freshness policy. Providers and PP's merge
/// rules stay in PortfolioMarketData. Injected downloads keep checks offline.
@MainActor struct QuoteDownloads {
  var historical: @MainActor (Security, String, String?, String?) async throws -> QuoteResult = {
    try await downloadQuotes(for: $0, from: $1, ppAccessToken: $2, apiKey: $3)
  }
  var latest: @MainActor (Security, String?, String?) async throws -> LatestQuote? = {
    try await downloadLatestQuote(for: $0, ppAccessToken: $1, apiKey: $2)
  }
  var today: @MainActor () -> String = { ReportDate.day(Date()) }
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
func quoteHistoryStart(for security: Security, asOf today: String) -> String {
  let format = quoteDateFormat()
  let last = security.prices.map(\.date).filter { $0 <= today }.sorted(by: >)
    .first { quoteDate($0, format: format) != nil }
  guard let last, let date = quoteDate(today, format: format) else { return "2000-01-01" }
  let overlap = format.string(from: date.addingTimeInterval(-28 * 86400))
  return min(last, overlap)
}

/// Three calendar days are tolerated: Friday remains current through Monday.
/// This intentionally does not require a quote for every day or assume that a
/// successful HTTP response means the stored data is current.
func quoteFreshnessWarnings(_ securities: [Security], asOf today: String) -> [String] {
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
  var warnings: [String] = []
  for security in securities where security.retired != true {
    let observations = security.prices + (security.latest.map { [$0] } ?? [])
    let valid = observations.filter { price in
      parsedDate(price.date) != nil && price.date <= today
        && Decimal(string: price.value).map { !$0.isNaN && $0 > 0 } == true
    }
    if valid.count != observations.count {
      warnings.append(L10n.text("%@: quote data contains an invalid date or value. Please review the quote source.", security.name))
    }
    if let last = valid.map(\.date).max(), let date = parsedDate(last) {
      if now.timeIntervalSince(date) > 3 * 86400 {
        warnings.append(L10n.text("%@: the last quote is from %@, more than three days ago. Please check the quote source or add missing quotes.", security.name, last))
      }
    } else {
      warnings.append(L10n.text("%@: no quote data is available. Please configure a quote source or add quotes.", security.name))
    }
  }
  return warnings
}
