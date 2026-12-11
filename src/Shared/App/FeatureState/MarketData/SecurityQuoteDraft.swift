import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import PortfolioMarketData

/// The platform editors own their layout; feed identifiers and persisted configuration
/// stay identical when a security is edited on either platform.
package struct SecurityQuoteDraft {
  // Report the current input so an editor can locate a thrown error without
  // repeating validation, interpreting translated strings or changing the error.
  package enum Field {
    case ticker, currency, schemeCode, isin, assetClass, dataset
    case historicalURL, tableColumns, historicalPaths, historicalOptions
    case latestURL, latestPaths, latestOptions
  }

  package var feed: String
  package var skipsQuoteUpdates: Bool
  package var coinID: String
  package var schemeCode: String
  package var siftingAssetClass: String
  package var quandl: QuandlQuoteDraft
  package var calendar: String
  package var feedURL: String
  package var dateColumn: String
  package var priceColumn: String
  package var dateFormat: String
  package var jsonSettings: [String: String]
  package var latestQuote: LatestQuoteDraft

  package init(_ security: Security? = nil) {
    let properties = security?.feedProperties ?? [:]
    // A missing feed on an existing/imported security remains manual.
    feed = security == nil ? SecurityDiscoveryProvider.defaultProvider.rawValue : security?.feed ?? "MANUAL"
    skipsQuoteUpdates = security?.skipsQuoteUpdates ?? false
    coinID = properties["COINGECKOCOINID"] ?? ""
    schemeCode = properties["SCHEMECODE"] ?? ""
    siftingAssetClass = properties["SIFTINGASSETCLASS"] ?? "stocks"
    quandl = QuandlQuoteDraft(security)
    calendar = security?.calendar ?? "default"
    feedURL = security?.feedUrl ?? ""
    dateColumn = displayedColumn(properties["DATE_COLUMN"])
    priceColumn = displayedColumn(properties["PRICE_COLUMN"])
    dateFormat = properties["DATE_FORMAT"] ?? ""
    jsonSettings = properties.filter { HistoricalJSONQuoteDraft.keys.contains($0.key) }
    latestQuote = LatestQuoteDraft(security)
  }

  package var latestEffectiveFeed: String { latestQuote.effectiveFeed(historical: feed) }
  package func usesFeed(_ id: String) -> Bool { feed == id || latestEffectiveFeed == id }

  package func apply(
    to row: inout Security, original current: Security?, validating: (Field) -> Void = { _ in }
  ) throws {
    let currency = row.currency
    if current == nil || current?.feed != nil || feed != "MANUAL" { row.feed = feed }
    if current?.calendar != nil || calendar != "default" { row.calendar = calendar }
    if quotePairExamples[feed] != nil,
      current?.feed != feed || row.ticker != current?.ticker
    {
      validating(.ticker)
      let pattern = feed == "BITFINEX" ? #"^[A-Z0-9:]+$"# : #"^[A-Z0-9_]+$"#
      guard let pair = row.ticker?.uppercased(),
        pair.range(of: pattern, options: .regularExpression) != nil
      else { throw ViewInputError(L10n.text("Enter a valid trading pair.")) }
      row.ticker = pair
    }
    if feed == "ECBSDW", current?.feed != feed || row.ticker != current?.ticker {
      validating(.ticker)
      guard let series = row.ticker,
        ecbQuoteSeries.contains(where: { $0.id == series })
          || (series.range(of: #"^[A-Za-z0-9,._/-]+$"#, options: .regularExpression) != nil
            && !series.contains("..") && series.contains("/"))
      else {
        throw ViewInputError(L10n.text("Select an ECB series or enter a valid ID."))
      }
    }
    if feed == "EUROSTATHICP", current?.feed != feed || row.ticker != current?.ticker {
      validating(.ticker)
      guard let region = row.ticker?.uppercased(),
        region.range(of: #"^[A-Z0-9_]{2,12}$"#, options: .regularExpression) != nil
      else { throw ViewInputError(L10n.text("Enter a valid Eurostat region code.")) }
      row.ticker = region
    }
    if usesFeed("MFAPI") {
      var properties = row.feedProperties ?? [:]
      let code = optionalQuoteField(schemeCode)
      if current?.feed != feed || latestQuote.feed != (current?.latestFeed ?? "")
        || currency != current?.currency
        || code != properties["SCHEMECODE"]
      {
        validating(.currency)
        guard currency == "INR" else {
          throw ViewInputError(L10n.text("MFAPI requires INR as the security currency."))
        }
        validating(.schemeCode)
        guard let code, code.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil
        else { throw ViewInputError(L10n.text("Enter the numeric MFAPI scheme code.")) }
        properties["SCHEMECODE"] = code
        row.feedProperties = properties
      }
    }
    if usesFeed("AMFIINDIA"),
      current?.feed != feed || latestQuote.feed != (current?.latestFeed ?? "")
        || currency != current?.currency || row.isin != current?.isin
    {
      validating(.currency)
      guard currency == "INR" else {
        throw ViewInputError(L10n.text("AMFI India requires INR as the security currency."))
      }
      validating(.isin)
      guard row.isin != nil else {
        throw ViewInputError(L10n.text("Enter the ISIN of the AMFI fund."))
      }
    }
    if usesFeed("COINGECKO") {
      var properties = row.feedProperties ?? [:]
      properties["COINGECKOCOINID"] = optionalQuoteField(coinID)
      row.feedProperties = properties.isEmpty ? nil : properties
    }
    if usesFeed("SIFTING") {
      let key = "SIFTINGASSETCLASS"
      var properties = row.feedProperties ?? [:]
      if siftingAssetClass != (properties[key] ?? "stocks") {
        validating(.assetClass)
        guard siftingAssetClasses.contains(where: { $0.0 == siftingAssetClass }) else {
          throw ViewInputError(L10n.text("Select a valid Sifting asset class."))
        }
        properties[key] = siftingAssetClass
        row.feedProperties = properties
      }
    }
    if usesFeed(QuandlQuoteDraft.feed) {
      validating(.dataset)
      try quandl.apply(to: &row, original: current)
    }
    if quoteURLFeeds.contains(feed) {
      let url = optionalQuoteField(feedURL)
      if current?.feed != feed || url != current?.feedUrl {
        validating(.historicalURL)
        guard let url, let address = URLComponents(string: url), address.scheme == "https",
          address.host != nil, address.user == nil, address.password == nil
        else {
          throw ViewInputError(L10n.text("Enter an HTTPS URL without credentials."))
        }
      }
      row.feedUrl = url
    }
    if usesFeed("GENERIC_HTML_TABLE") {
      var properties = row.feedProperties ?? [:]
      if dateColumn != displayedColumn(properties["DATE_COLUMN"]) {
        validating(.tableColumns)
        properties["DATE_COLUMN"] = try storedColumn(
          dateColumn, label: L10n.text("Date Column"))
      }
      if priceColumn != displayedColumn(properties["PRICE_COLUMN"]) {
        validating(.tableColumns)
        properties["PRICE_COLUMN"] = try storedColumn(
          priceColumn, label: L10n.text("Quote Column"))
      }
      properties["DATE_FORMAT"] = optionalQuoteField(dateFormat)
      row.feedProperties = properties.isEmpty ? nil : properties
    }
    if feed == "GENERIC-JSON" {
      try HistoricalJSONQuoteDraft.apply(
        jsonSettings, to: &row, original: current, validating: validating)
    }
    try latestQuote.apply(to: &row, original: current, validating: validating)
    row.skipsQuoteUpdates = skipsQuoteUpdates
  }
}

package func validatedSecurityISIN(_ input: String, previous: String?) throws -> String? {
  let entered = optionalQuoteField(input)
  let isin = entered == previous ? previous : entered?.uppercased()
  if let isin, isin != previous,
    isin.range(of: #"^[A-Z]{2}[A-Z0-9]{9}[0-9]$"#, options: .regularExpression) == nil
  {
    throw ViewInputError(L10n.text("The ISIN format is invalid."))
  }
  return isin
}

package func validateSecurityQuoteCurrency(
  _ currency: String, previous row: Security, current: Security?, ticker: String, feed: String,
  document: PortfolioDocument
) throws {
  if row.currency != currency
    && (document.transactions.contains { $0.securityId == row.id } || !row.prices.isEmpty
      || current?.latest != nil)
  {
    throw ViewInputError(L10n.text("The security currency is fixed once quotes or transactions exist."))
  }
  if let current, canRepairYahooIndexCurrency(current, in: document), currency != current.currency {
    throw ViewInputError(L10n.text("Use Correct index currency to review and migrate existing quotes."))
  }
  if current == nil, ["^GSPC", "^NDX"].contains(ticker),
    ["YAHOO", "YAHOO-ADJUSTEDCLOSE"].contains(feed), currency != "USD"
  {
    throw ViewInputError(L10n.text(
      "These Yahoo indices require USD as the quote currency. EUR reports convert the values automatically."))
  }
}
