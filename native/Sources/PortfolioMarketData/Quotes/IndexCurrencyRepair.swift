import Foundation
import PortfolioCore

public enum IndexQuoteTreatment: String, CaseIterable, Sendable {
  case reload, alreadyUSD, convert
}

public enum IndexCurrencyRepairError: Error, LocalizedError {
  case unavailable, incomplete
  public var errorDescription: String? {
    switch self {
    case .unavailable:
      "This correction requires an unbooked Yahoo S&P 500 or NASDAQ 100 index with matching historical and latest sources."
    case .incomplete:
      "The replacement quotes do not cover the existing history completely. No changes were saved."
    }
  }
}

/// Deliberately limited to the two reviewed Yahoo listings. Currency metadata
/// alone cannot establish the currency of previously imported numeric values.
public func canRepairYahooIndexCurrency(_ security: Security, in document: PortfolioDocument) -> Bool {
  let latest = configuredLatestSecurity(for: security)
  return ["^GSPC", "^NDX"].contains(security.ticker ?? "")
    && ["YAHOO", "YAHOO-ADJUSTEDCLOSE"].contains(security.feed ?? "")
    && ["YAHOO", "YAHOO-ADJUSTEDCLOSE"].contains(latest.feed ?? "")
    && latest.ticker == security.ticker && security.currency != "USD"
    && !document.transactions.contains { $0.securityId == security.id }
}

/// Pure preview: caller must guard document identity/revision, create a backup,
/// and commit this candidate atomically only after the user reviews it.
public func repairingYahooIndexCurrency(
  in document: PortfolioDocument, securityId: String, treatment: IndexQuoteTreatment,
  history: QuoteResult? = nil, latest: LatestQuote? = nil, asOf today: String
) throws -> PortfolioDocument {
  guard let index = document.securities.firstIndex(where: { $0.id == securityId }),
    canRepairYahooIndexCurrency(document.securities[index], in: document)
  else { throw IndexCurrencyRepairError.unavailable }
  let original = document.securities[index]
  var repaired = original
  switch treatment {
  case .alreadyUSD:
    // Validate the numbers without applying any FX factor.
    repaired.currency = "USD"
    _ = try convertingSecurityQuotes(repaired, to: "USD", rates: [])
  case .convert:
    repaired = try convertingSecurityQuotes(original, to: "USD", rates: document.exchangeRates ?? [])
  case .reload:
    guard let history, history.warnings.isEmpty, !history.prices.isEmpty,
      Set(history.prices.map(\.date)).count == history.prices.count,
      let latest, latest.warnings.isEmpty,
      history.prices.allSatisfy({ $0.date <= today }), latest.price.date <= today,
      Set(original.prices.map(\.date)).isSubset(of: Set(history.prices.map(\.date))),
      original.latest.map({ latest.price.date >= $0.date }) ?? true
    else { throw IndexCurrencyRepairError.incomplete }
    repaired.currency = "USD"
    repaired.prices = history.prices.sorted { $0.date < $1.date }
    repaired.latest = latest.price
    repaired.latestDetails = latest.details
    repaired = try convertingSecurityQuotes(repaired, to: "USD", rates: [])
  }
  // Source paths, IDs, classifications, events and all reference metadata survive.
  var result = document
  result.securities[index] = repaired
  return result
}
