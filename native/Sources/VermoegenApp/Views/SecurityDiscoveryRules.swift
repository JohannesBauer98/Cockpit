import Foundation
import PortfolioCore
import PortfolioMarketData

enum SecurityDiscoveryProvider: String, CaseIterable, Identifiable {
  case portfolioPerformance = "PP"
  case yahoo = "YAHOO"
  case twelveData = "TWELVEDATA"
  case finnhub = "FINNHUB-CANDLE"
  case eodHistoricalData = "EODHISTORICALDATA"
  case leeway = "LEEWAY"
  case coinGecko = "COINGECKO"
  case divvyDiary = "DIVVYDIARY"

  var id: String { rawValue }

  var title: String {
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

  var isinOnly: Bool { self == .leeway || self == .divvyDiary }
  var requiresKey: Bool { self != .portfolioPerformance && self != .yahoo && self != .coinGecko }

  var prompt: String {
    if isinOnly { return "ISIN" }
    if self == .coinGecko { return L10n.text("Name oder Coin-ID") }
    if self == .finnhub { return L10n.text("Ticker oder ISIN") }
    return L10n.text("Name, ISIN oder Ticker")
  }

  func searchQuery(_ input: String) throws -> String {
    let value = WorkbenchFormat.trimmed(input)
    if self == .leeway {
      let isin = value.uppercased()
      guard isValidSearchISIN(isin) else {
        throw ViewInputError(L10n.text("Gib für Leeway eine gültige ISIN ein."))
      }
      return isin
    }
    if self == .divvyDiary {
      let isin = value.uppercased()
      guard isin.range(of: #"^[A-Z]{2}[A-Z0-9]{9}[0-9]$"#, options: .regularExpression) != nil
      else { throw ViewInputError(L10n.text("Gib für %@ eine ISIN ein.", title)) }
      return isin
    }
    return value
  }

  func credential(read: (QuoteAPIProvider) throws -> String?) throws -> String? {
    if self == .portfolioPerformance || self == .yahoo { return nil }
    guard let provider = QuoteAPIProvider(rawValue: rawValue) else {
      throw ViewInputError(L10n.text("Die Schlüsselbund-Zuordnung für %@ fehlt.", title))
    }
    let key = try read(provider).map(WorkbenchFormat.trimmed).flatMap { $0.isEmpty ? nil : $0 }
    if requiresKey && key == nil {
      throw ViewInputError(L10n.text("Hinterlege den API-Schlüssel für %@ in den Einstellungen.", title))
    }
    return key
  }
}

struct SecurityDiscoveryRequest: Equatable {
  let project: UUID
  let generation: UUID
  let provider: SecurityDiscoveryProvider
  let query: String
}

struct SecurityDiscoveryAnswer {
  let request: SecurityDiscoveryRequest
  let response: SecuritySearchResponse

  func matching(_ current: SecurityDiscoveryRequest) -> SecuritySearchResponse? {
    request == current ? response : nil
  }

  func result(id: String, matching current: SecurityDiscoveryRequest) -> SecuritySearchResult? {
    matching(current)?.results.first { $0.id == id }
  }
}

struct SecurityDuplicate: Identifiable {
  let security: Security
  let matchesISIN: Bool
  let matchesTicker: Bool

  var id: String { security.id }
  var matchingFields: String {
    [matchesISIN ? "ISIN" : nil, matchesTicker ? "Ticker" : nil].compactMap { $0 }
      .joined(separator: L10n.text(" und "))
  }
}

func discoveryCurrency(_ source: String?) -> String? {
  guard let source, source.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil
  else { return nil }
  return source
}

func discoveryInitialQuote(
  _ price: Price?, details: LatestQuoteDetails?, sourceCurrency: String?, confirmedCurrency: String
) -> (price: Price?, details: LatestQuoteDetails?) {
  guard let price, let currency = discoveryCurrency(sourceCurrency), currency == confirmedCurrency
  else { return (nil, nil) }
  return (price, details)
}

func discoveredSecurity(_ result: SecuritySearchResult, id: String = UUID().uuidString) -> Security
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
