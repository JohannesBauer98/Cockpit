import Foundation
import PortfolioCore

struct SecurityDuplicate: Identifiable {
  let security: Security
  let matchesISIN: Bool
  let matchesTicker: Bool

  var id: String { security.id }
  var matchingFields: String {
    [matchesISIN ? "ISIN" : nil, matchesTicker ? "Ticker" : nil].compactMap { $0 }
      .joined(separator: " und ")
  }
}

func discoveryCurrency(_ source: String?) -> String? {
  guard let source, source.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil
  else { return nil }
  return source
}

func securityDuplicates(
  isin: String?, ticker: String?, in document: PortfolioDocument
) -> [SecurityDuplicate] {
  func normalized(_ value: String?) -> String? {
    guard let value else { return nil }
    let result = WorkbenchFormat.trimmed(value).uppercased()
    return result.isEmpty ? nil : result
  }
  let isin = normalized(isin)
  let ticker = normalized(ticker)
  return document.securities.compactMap { security in
    let matchesISIN = isin != nil && isin == normalized(security.isin)
    let matchesTicker = ticker != nil && ticker == normalized(security.ticker)
    guard matchesISIN || matchesTicker else { return nil }
    return SecurityDuplicate(
      security: security, matchesISIN: matchesISIN, matchesTicker: matchesTicker)
  }.sorted { lhs, rhs in
    if lhs.matchesISIN != rhs.matchesISIN { return lhs.matchesISIN }
    return lhs.security.name.localizedStandardCompare(rhs.security.name) == .orderedAscending
  }
}
