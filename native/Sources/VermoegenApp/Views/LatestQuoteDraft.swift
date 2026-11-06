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
    else { throw ViewInputError(L10n.text("Gib den Datensatzcode im Format DATABASE/DATASET ein.")) }
    let column = WorkbenchFormat.trimmed(close)
    var properties = security.feedProperties ?? [:]
    properties[Self.codeKey] = dataset
    properties[Self.closeKey] = column.isEmpty ? nil : column
    security.feedProperties = properties
  }
}

enum HistoricalJSONQuoteDraft {
  private static let factorKey = "GENERIC-JSON-FACTOR"
  static let keys = [
    "GENERIC-JSON-DATE", "GENERIC-JSON-CLOSE", "GENERIC-JSON-DATE-FORMAT",
    "GENERIC-JSON-DATE-TIMEZONE", "GENERIC-JSON-DATE-LOCALE", factorKey,
  ]

  static func apply(_ settings: [String: String], to security: inout Security, original: Security?)
    throws
  {
    let previous = original?.feedProperties ?? [:]
    let changes = keys.filter { (settings[$0] ?? "") != (previous[$0] ?? "") }
    guard original?.feed != "GENERIC-JSON" || !changes.isEmpty else { return }
    guard nonemptyJSONSetting(settings["GENERIC-JSON-DATE"]) != nil,
      nonemptyJSONSetting(settings["GENERIC-JSON-CLOSE"]) != nil
    else { throw ViewInputError(L10n.text("Gib die JSON-Pfade für Datum und Schlusskurs ein.")) }
    if let timezone = nonemptyJSONSetting(settings["GENERIC-JSON-DATE-TIMEZONE"]),
      TimeZone(identifier: timezone) == nil
    {
      throw ViewInputError(L10n.text("Die JSON-Zeitzone ist ungültig."))
    }
    var properties = security.feedProperties ?? [:]
    for key in changes {
      let input = nonemptyJSONSetting(settings[key])
      properties[key] = key == factorKey ? try editedJSONQuoteFactor(input) : input
    }
    security.feedProperties = properties.isEmpty ? nil : properties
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
        throw ViewInputError(L10n.text("Gib eine HTTPS-Adresse ohne Zugangsdaten für den letzten Kurs ein."))
      }
      updated.latestFeedURL = url
    }
    if feed == "GENERIC-JSON" && (feedChanged || json != previous.json) {
      guard Self.nonempty(json["DATE"] ?? "") != nil, Self.nonempty(json["CLOSE"] ?? "") != nil
      else {
        throw ViewInputError(
          L10n.text("Gib für den letzten Kurs die JSON-Pfade für Datum und Schlusskurs ein."))
      }
      if let timezone = Self.nonempty(json["DATE-TIMEZONE"] ?? ""),
        TimeZone(identifier: timezone) == nil
      {
        throw ViewInputError(L10n.text("Die JSON-Zeitzone für den letzten Kurs ist ungültig."))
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

  static func jsonKey(_ field: String) -> String {
    "GENERIC-JSON-" + field + "-LATEST"
  }

  private static func nonempty(_ value: String) -> String? {
    let trimmed = WorkbenchFormat.trimmed(value)
    return trimmed.isEmpty ? nil : trimmed
  }
}

private func nonemptyJSONSetting(_ value: String?) -> String? {
  value.map(WorkbenchFormat.trimmed).flatMap { $0.isEmpty ? nil : $0 }
}

private func editedJSONQuoteFactor(_ input: String?) throws -> String? {
  guard let input else { return nil }
  let normalized = try WorkbenchFormat.localizedDecimal(input, label: L10n.text("Kursfaktor"))
  guard (WorkbenchFormat.decimal(normalized) ?? 0) > 0 else {
    throw ViewInputError(L10n.text("Der Kursfaktor muss größer als null sein."))
  }
  return normalized
}
