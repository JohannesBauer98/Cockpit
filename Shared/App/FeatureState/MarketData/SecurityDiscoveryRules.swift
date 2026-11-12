import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import PortfolioMarketData

package enum SecurityDiscoveryProvider: String, CaseIterable, Identifiable {
  case portfolioPerformance = "PP"
  case yahoo = "YAHOO"
  case twelveData = "TWELVEDATA"
  case finnhub = "FINNHUB-CANDLE"
  case eodHistoricalData = "EODHISTORICALDATA"
  case leeway = "LEEWAY"
  case coinGecko = "COINGECKO"
  case divvyDiary = "DIVVYDIARY"

  /// Used only when starting discovery or creating a security without a source suggestion.
  package static let defaultProvider: Self = .yahoo

  package var id: String { rawValue }

  package var title: String {
    switch self {
    case .portfolioPerformance: "Portfolio Performance"
    case .yahoo: "Yahoo Finance"
    case .twelveData: "Twelve Data"
    case .finnhub: "Finnhub"
    case .eodHistoricalData: "EOD Historical Data"
    case .leeway: "Leeway"
    case .coinGecko: "CoinGecko"
    case .divvyDiary: "DivvyDiary"
    }
  }

  package var isinOnly: Bool { self == .leeway || self == .divvyDiary }
  package var requiresKey: Bool {
    self != .portfolioPerformance && self != .yahoo && self != .coinGecko
  }

  package var prompt: String {
    if isinOnly { return "ISIN" }
    if self == .coinGecko { return L10n.text("Name or Coin ID") }
    if self == .finnhub { return L10n.text("Ticker or ISIN") }
    return L10n.text("Name, ISIN or ticker")
  }

  package func searchQuery(_ input: String) throws -> String {
    let value = WorkbenchFormat.trimmed(input)
    if self == .leeway {
      let isin = value.uppercased()
      guard isValidSearchISIN(isin) else {
        throw ViewInputError(L10n.text("Enter a valid ISIN for Leeway."))
      }
      return isin
    }
    if self == .divvyDiary {
      let isin = value.uppercased()
      guard isin.range(of: #"^[A-Z]{2}[A-Z0-9]{9}[0-9]$"#, options: .regularExpression) != nil
      else { throw ViewInputError(L10n.text("Enter an ISIN for %@.", title)) }
      return isin
    }
    return value
  }

  package func credential(read: (QuoteAPIProvider) throws -> String?) throws -> String? {
    if self == .portfolioPerformance || self == .yahoo { return nil }
    guard let provider = QuoteAPIProvider(rawValue: rawValue) else {
      throw ViewInputError(L10n.text("The Keychain mapping for %@ is missing.", title))
    }
    let key = try read(provider).map(WorkbenchFormat.trimmed).flatMap { $0.isEmpty ? nil : $0 }
    if requiresKey && key == nil {
      throw ViewInputError(L10n.text("Add the API key for %@ in Settings.", title))
    }
    return key
  }
}

package struct SecurityDiscoveryRequest: Equatable {
  package let project: UUID
  package let generation: UUID
  package let provider: SecurityDiscoveryProvider
  package let query: String

  package init(project: UUID, generation: UUID, provider: SecurityDiscoveryProvider, query: String)
  {
    self.project = project
    self.generation = generation
    self.provider = provider
    self.query = query
  }
}

package struct SecurityDiscoveryAnswer {
  package let request: SecurityDiscoveryRequest
  package let response: SecuritySearchResponse

  package func matching(_ current: SecurityDiscoveryRequest) -> SecuritySearchResponse? {
    request == current ? response : nil
  }

  package func result(id: String, matching current: SecurityDiscoveryRequest)
    -> SecuritySearchResult?
  {
    matching(current)?.results.first { $0.id == id }
  }

  package init(request: SecurityDiscoveryRequest, response: SecuritySearchResponse) {
    self.request = request
    self.response = response
  }
}

package struct SecurityDuplicate: Identifiable {
  package let security: Security
  package let matchesISIN: Bool
  package let matchesTicker: Bool

  package var id: String { security.id }
  package var matchingFields: String {
    [matchesISIN ? "ISIN" : nil, matchesTicker ? "Ticker" : nil].compactMap { $0 }
      .joined(separator: L10n.text(" and "))
  }

  package init(security: Security, matchesISIN: Bool, matchesTicker: Bool) {
    self.security = security
    self.matchesISIN = matchesISIN
    self.matchesTicker = matchesTicker
  }
}

package func discoveryCurrency(_ source: String?) -> String? {
  guard let source, source.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil
  else { return nil }
  return source
}

package func discoveryInitialQuote(
  _ price: Price?, details: LatestQuoteDetails?, sourceCurrency: String?, confirmedCurrency: String
) -> (price: Price?, details: LatestQuoteDetails?) {
  guard let price, let currency = discoveryCurrency(sourceCurrency), currency == confirmedCurrency
  else { return (nil, nil) }
  return (price, details)
}

package func discoveredSecurity(_ result: SecuritySearchResult, id: String = UUID().uuidString)
  -> Security
{
  let currency = discoveryCurrency(result.currency) ?? ""
  let quote = discoveryInitialQuote(
    result.latest, details: result.latestDetails, sourceCurrency: result.currency,
    confirmedCurrency: currency)
  return Security(
    id: id, name: result.name, currency: currency, isin: result.isin, wkn: result.wkn,
    ticker: result.symbol, feed: result.provider, feedUrl: result.feedURL,
    latestFeed: result.latestFeed,
    feedProperties: result.feedProperties, latest: quote.price, latestDetails: quote.details)
}

package func securityDuplicates(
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
