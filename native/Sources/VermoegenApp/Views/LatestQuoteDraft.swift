import Foundation
import PortfolioCore

let quoteURLFeeds: Set<String> = ["GENERIC-JSON", "GENERIC_HTML_TABLE", "CREDITSUISSE_HTML_TABLE"]

struct QuandlQuoteDraft {
  static let feed = "QUANDL-DATASETS"
  private static let codeKey = "QUANDLCODE"
  private static let closeKey = "QUANDLCLOSE"
  var code: String
  var close: String

  init(_ security: Security? = nil) {
    code = security?.feedProperties?[Self.codeKey] ?? ""
    close = security?.feedProperties?[Self.closeKey] ?? ""
  }

  func apply(to security: inout Security, original: Security?) throws {
    let previous = Self(original)
    let wasActive = original?.feed == Self.feed || original?.latestFeed == Self.feed
    guard !wasActive || code != previous.code || close != previous.close else { return }
    let dataset = WorkbenchFormat.trimmed(code)
    guard dataset.range(of: #"^[A-Za-z0-9_-]+/[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil
    else { throw ViewInputError("Gib den Datensatzcode im Format DATABASE/DATASET ein.") }
    let column = WorkbenchFormat.trimmed(close)
    var properties = security.feedProperties ?? [:]
    properties[Self.codeKey] = dataset
    properties[Self.closeKey] = column.isEmpty ? nil : column
    security.feedProperties = properties
  }
}

struct LatestQuoteDraft {
  static let tickerKey = "TICKER-SYMBOL-LATEST"
  static let jsonFields = [
    "DATE", "CLOSE", "HIGH", "LOW", "VOLUME", "DATE-FORMAT", "DATE-TIMEZONE", "DATE-LOCALE",
    "FACTOR",
  ]

  var feed: String
  var ticker: String
  var url: String
  var json: [String: String]

  init(_ security: Security? = nil) {
    feed = security?.latestFeed ?? ""
    ticker = security?.feedProperties?[Self.tickerKey] ?? ""
    url = security?.latestFeedURL ?? ""
    json = Dictionary(
      uniqueKeysWithValues: Self.jsonFields.compactMap { field in
        security?.feedProperties?[Self.jsonKey(field)].map { (field, $0) }
      })
  }

  func effectiveFeed(historical: String) -> String {
    let choice = WorkbenchFormat.trimmed(feed)
    return choice.isEmpty ? historical : choice
  }

  func apply(to security: inout Security, original: Security?) throws {
    let previous = Self(original)
    var updated = security
    var properties = security.feedProperties ?? [:]
    let feedChanged = feed != previous.feed
    if feedChanged { updated.latestFeed = Self.nonempty(feed) }
    if ticker != previous.ticker { properties[Self.tickerKey] = Self.nonempty(ticker) }
    if quoteURLFeeds.contains(feed) && (feedChanged || url != previous.url) {
      guard let url = Self.nonempty(url), let address = URLComponents(string: url),
        address.scheme == "https", address.host != nil, address.user == nil, address.password == nil
      else {
        throw ViewInputError("Gib eine HTTPS-Adresse ohne Zugangsdaten für den letzten Kurs ein.")
      }
      updated.latestFeedURL = url
    }
    if feed == "GENERIC-JSON" && (feedChanged || json != previous.json) {
      guard Self.nonempty(json["DATE"] ?? "") != nil, Self.nonempty(json["CLOSE"] ?? "") != nil
      else {
        throw ViewInputError(
          "Gib für den letzten Kurs die JSON-Pfade für Datum und Schlusskurs ein.")
      }
      if let timezone = Self.nonempty(json["DATE-TIMEZONE"] ?? ""),
        TimeZone(identifier: timezone) == nil
      {
        throw ViewInputError("Die JSON-Zeitzone für den letzten Kurs ist ungültig.")
      }
      for field in Self.jsonFields {
        properties[Self.jsonKey(field)] = Self.nonempty(json[field] ?? "")
      }
      let factorKey = Self.jsonKey("FACTOR")
      if let factor = properties[factorKey] {
        let normalized = try WorkbenchFormat.localizedDecimal(factor, label: "Kursfaktor")
        guard (WorkbenchFormat.decimal(normalized) ?? 0) > 0 else {
          throw ViewInputError("Der Kursfaktor muss größer als null sein.")
        }
        properties[factorKey] = normalized
      }
    }
    if properties != (security.feedProperties ?? [:]) {
      updated.feedProperties = properties.isEmpty ? nil : properties
    }
    security = updated
  }

  static func jsonKey(_ field: String) -> String {
    "GENERIC-JSON-" + field + "-LATEST"
  }

  private static func nonempty(_ value: String) -> String? {
    let trimmed = WorkbenchFormat.trimmed(value)
    return trimmed.isEmpty ? nil : trimmed
  }
}
