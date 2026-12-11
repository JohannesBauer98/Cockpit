import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package let quoteURLFeeds: Set<String> = [
  "GENERIC-JSON", "GENERIC_HTML_TABLE", "CREDITSUISSE_HTML_TABLE",
]

package struct QuandlQuoteDraft {
  package static let feed = "QUANDL-DATASETS"
  private static let codeKey = "QUANDLCODE"
  private static let closeKey = "QUANDLCLOSE"
  package var code: String
  package var close: String

  package init(_ security: Security? = nil) {
    code = security?.feedProperties?[Self.codeKey] ?? ""
    close = security?.feedProperties?[Self.closeKey] ?? ""
  }

  package func apply(to security: inout Security, original: Security?) throws {
    let previous = Self(original)
    let wasActive = original?.feed == Self.feed || original?.latestFeed == Self.feed
    guard !wasActive || code != previous.code || close != previous.close else { return }
    let dataset = WorkbenchFormat.trimmed(code)
    guard dataset.range(of: #"^[A-Za-z0-9_-]+/[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil
    else { throw ViewInputError(L10n.text("Enter the dataset code in DATABASE/DATASET format.")) }
    let column = WorkbenchFormat.trimmed(close)
    var properties = security.feedProperties ?? [:]
    properties[Self.codeKey] = dataset
    properties[Self.closeKey] = column.isEmpty ? nil : column
    security.feedProperties = properties
  }
}

package enum HistoricalJSONQuoteDraft {
  private static let factorKey = "GENERIC-JSON-FACTOR"
  package static let keys = [
    "GENERIC-JSON-DATE", "GENERIC-JSON-CLOSE", "GENERIC-JSON-DATE-FORMAT",
    "GENERIC-JSON-DATE-TIMEZONE", "GENERIC-JSON-DATE-LOCALE", factorKey,
  ]

  package static func apply(
    _ settings: [String: String], to security: inout Security, original: Security?,
    validating: (SecurityQuoteDraft.Field) -> Void = { _ in }
  ) throws {
    let previous = original?.feedProperties ?? [:]
    let changes = keys.filter { (settings[$0] ?? "") != (previous[$0] ?? "") }
    guard original?.feed != "GENERIC-JSON" || !changes.isEmpty else { return }
    validating(.historicalPaths)
    guard nonemptyJSONSetting(settings["GENERIC-JSON-DATE"]) != nil,
      nonemptyJSONSetting(settings["GENERIC-JSON-CLOSE"]) != nil
    else { throw ViewInputError(L10n.text("Enter the JSON paths for the date and closing price.")) }
    validating(.historicalOptions)
    if let timezone = nonemptyJSONSetting(settings["GENERIC-JSON-DATE-TIMEZONE"]),
      TimeZone(identifier: timezone) == nil
    {
      throw ViewInputError(L10n.text("The JSON time zone is invalid."))
    }
    var properties = security.feedProperties ?? [:]
    for key in changes {
      let input = nonemptyJSONSetting(settings[key])
      properties[key] = key == factorKey ? try editedJSONQuoteFactor(input) : input
    }
    security.feedProperties = properties.isEmpty ? nil : properties
  }
}

package struct LatestQuoteDraft {
  package static let tickerKey = "TICKER-SYMBOL-LATEST"
  package static let jsonFields = [
    "DATE", "CLOSE", "HIGH", "LOW", "VOLUME", "DATE-FORMAT", "DATE-TIMEZONE", "DATE-LOCALE",
    "FACTOR",
  ]

  package var feed: String
  package var ticker: String
  package var url: String
  package var json: [String: String]

  package init(_ security: Security? = nil) {
    feed = security?.latestFeed ?? ""
    ticker = security?.feedProperties?[Self.tickerKey] ?? ""
    url = security?.latestFeedURL ?? ""
    json = Dictionary(
      uniqueKeysWithValues: Self.jsonFields.compactMap { field in
        security?.feedProperties?[Self.jsonKey(field)].map { (field, $0) }
      })
  }

  package func effectiveFeed(historical: String) -> String {
    let choice = WorkbenchFormat.trimmed(feed)
    return choice.isEmpty ? historical : choice
  }

  package func apply(
    to security: inout Security, original: Security?,
    validating: (SecurityQuoteDraft.Field) -> Void = { _ in }
  ) throws {
    let previous = Self(original)
    var updated = security
    var properties = security.feedProperties ?? [:]
    let feedChanged = feed != previous.feed
    if feedChanged { updated.latestFeed = Self.nonempty(feed) }
    if ticker != previous.ticker { properties[Self.tickerKey] = Self.nonempty(ticker) }
    if quoteURLFeeds.contains(feed) && (feedChanged || url != previous.url) {
      validating(.latestURL)
      guard let url = Self.nonempty(url), let address = URLComponents(string: url),
        address.scheme == "https", address.host != nil, address.user == nil, address.password == nil
      else {
        throw ViewInputError(
          L10n.text("Enter an HTTPS URL without credentials for the latest quote."))
      }
      updated.latestFeedURL = url
    }
    if feed == "GENERIC-JSON" && (feedChanged || json != previous.json) {
      validating(.latestPaths)
      guard Self.nonempty(json["DATE"] ?? "") != nil, Self.nonempty(json["CLOSE"] ?? "") != nil
      else {
        throw ViewInputError(
          L10n.text("Enter the JSON paths for the latest quote's date and closing price."))
      }
      validating(.latestOptions)
      if let timezone = Self.nonempty(json["DATE-TIMEZONE"] ?? ""),
        TimeZone(identifier: timezone) == nil
      {
        throw ViewInputError(L10n.text("The JSON time zone for the latest quote is invalid."))
      }
      for field in Self.jsonFields where (json[field] ?? "") != (previous.json[field] ?? "") {
        let input = nonemptyJSONSetting(json[field])
        properties[Self.jsonKey(field)] =
          field == "FACTOR" ? try editedJSONQuoteFactor(input) : input
      }
    }
    if properties != (security.feedProperties ?? [:]) {
      updated.feedProperties = properties.isEmpty ? nil : properties
    }
    security = updated
  }

  package static func jsonKey(_ field: String) -> String {
    "GENERIC-JSON-" + field + "-LATEST"
  }

  private static func nonempty(_ value: String) -> String? {
    let trimmed = WorkbenchFormat.trimmed(value)
    return trimmed.isEmpty ? nil : trimmed
  }
}

package func nonemptyJSONSetting(_ value: String?) -> String? {
  value.map(WorkbenchFormat.trimmed).flatMap { $0.isEmpty ? nil : $0 }
}

package func editedJSONQuoteFactor(_ input: String?) throws -> String? {
  guard let input else { return nil }
  let normalized = try WorkbenchFormat.localizedDecimal(input, label: L10n.text("Price Factor"))
  guard (WorkbenchFormat.decimal(normalized) ?? 0) > 0 else {
    throw ViewInputError(L10n.text("The price factor must be greater than zero."))
  }
  return normalized
}
