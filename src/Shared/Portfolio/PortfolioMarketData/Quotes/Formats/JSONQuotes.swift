import Foundation
import PortfolioCore

private func jsonQuoteDate(
  _ value: Any, format: String?, timezone: TimeZone, locale: String, now: Date
) -> String? {
  if let value = value as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() { return nil }
  let text: String?
  if let n = value as? NSNumber, format == nil || format?.isEmpty == true {
    let number = n.doubleValue
    guard number.isFinite, number > Double(Int64.min), number < Double(Int64.max) else {
      return nil
    }
    text = String(n.int64Value)
  } else {
    text = (value as? String) ?? (value as? NSNumber)?.stringValue
  }
  guard let text else { return nil }
  let parser = DateFormatter()
  parser.locale = Locale(identifier: locale)
  parser.calendar = Calendar(identifier: .gregorian)
  parser.timeZone = TimeZone(secondsFromGMT: 0)
  parser.isLenient = false
  // PP 0.90.0 applies the configured zone's current offset to the local fields.
  let offset = timezone.secondsFromGMT(for: now)
  var date: Date?
  if let format, !format.isEmpty {
    parser.dateFormat = format.replacingOccurrences(of: "uuuu", with: "yyyy")
    date = parser.date(from: text)
    if !format.contains("H") && !format.contains("h"), let value = date {
      date = value.addingTimeInterval(86399)
    }
  } else if text.range(of: "^-?[0-9]+$", options: .regularExpression) != nil,
    let epoch = Double(text)
  {
    // Same seconds/milliseconds/days heuristic as GenericJSONQuoteFeed.
    let futureEpoch = 7_258_118_400.0 - Double(offset)
    let seconds =
      abs(epoch) > futureEpoch
      ? (epoch / 1000).rounded(.towardZero)
      : abs(epoch) < futureEpoch / 86400 ? epoch * 86400 : epoch
    date = Date(timeIntervalSince1970: seconds)
  } else {
    let local = text.replacingOccurrences(
      of: "(Z|[+-][0-9]{2}:[0-9]{2})(\\[[^]]+\\])?$", with: "", options: .regularExpression)
    guard
      local.range(
        of:
          "^[0-9]{4}-[0-9]{2}-[0-9]{2}(T([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9](\\.[0-9]{1,9})?)?)?$",
        options: .regularExpression) != nil
    else { return nil }
    for candidate in [
      "yyyy-MM-dd'T'HH:mm:ss.SSSSSSSSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm",
      "yyyy-MM-dd",
    ] {
      parser.dateFormat = candidate
      if let parsed = parser.date(from: local) {
        date = parsed.addingTimeInterval(local.count == 10 ? 86399 : 0)
        break
      }
    }
  }
  guard let date else { return nil }
  let shifted = date.addingTimeInterval(Double(offset))
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  let parts = calendar.dateComponents([.era, .year], from: shifted)
  guard parts.era == 1, let year = parts.year, (1...9999).contains(year) else { return nil }
  parser.dateFormat = "yyyy-MM-dd"
  return parser.string(from: shifted)
}

public func parseJSONQuotes(
  _ data: Data, properties: [String: String], now: Date = Date(), allowEmpty: Bool = false
) throws
  -> QuoteResult
{
  guard data.count <= 20 * 1024 * 1024,
    let datePath = properties["GENERIC-JSON-DATE"], let closePath = properties["GENERIC-JSON-CLOSE"]
  else {
    throw MarketDataError.invalid("Die JSON-Kursquelle benötigt einen Datums- und Schlusskurspfad.")
  }
  if properties.values.contains(where: { $0.contains("[?(") }) { try validateFilterJSON(data) }
  try validateJSONQuoteNumbers(data)
  let root = try JSONSerialization.jsonObject(with: data)
  let dates = try jsonValues(root, path: datePath)
  let closes = try jsonValues(root, path: closePath)
  guard dates.count == closes.count else {
    throw MarketDataError.invalid("JSON-Datums- und Kursreihen haben unterschiedliche Längen.")
  }
  func auxiliary(_ key: String) throws -> [Any]? {
    guard let path = properties["GENERIC-JSON-" + key], !path.isEmpty else { return nil }
    let values = try jsonValues(root, path: path)
    guard values.count == dates.count else {
      throw MarketDataError.invalid("JSON-\(key)-Werte passen nicht zur Anzahl der Kursdaten.")
    }
    return values
  }
  let highs = try auxiliary("HIGH")
  let lows = try auxiliary("LOW")
  let volumes = try auxiliary("VOLUME")
  let factorText = properties["GENERIC-JSON-FACTOR"] ?? "1"
  let factor = try boundedJSONDecimal(factorText)
  guard factor > 0,
    let timezone = TimeZone(identifier: properties["GENERIC-JSON-DATE-TIMEZONE"] ?? "UTC")
  else { throw MarketDataError.invalid("JSON-Kursfaktor oder Zeitzone ist ungültig.") }
  let format = properties["GENERIC-JSON-DATE-FORMAT"]
  if let format, format.range(of: "[XxOzVv]", options: .regularExpression) != nil {
    throw MarketDataError.invalid(
      "Zeitzonen im individuellen Datumsformat werden noch nicht unterstützt; bitte die separate Zeitzoneneinstellung verwenden."
    )
  }
  var prices: [String: Price] = [:]
  var details: [String: LatestQuoteDetails] = [:]
  var skipped = 0
  var truncatedStrings = 0
  for index in dates.indices {
    if index % 1024 == 0 { try Task.checkCancellation() }
    let rawDate = dates[index]
    let close = closes[index]
    if let close = close as? NSNumber, CFGetTypeID(close) == CFBooleanGetTypeID() {
      skipped += 1
      continue
    }
    let parsed = try jsonOriginalPrice(close)
    guard var value = parsed.0, value > 0,
      let date = jsonQuoteDate(
        rawDate, format: format, timezone: timezone,
        locale: properties["GENERIC-JSON-DATE-LOCALE"] ?? "en_US_POSIX", now: now)
    else {
      skipped += 1
      continue
    }
    if parsed.1 { truncatedStrings += 1 }
    value = try boundedJSONProduct(value, factor)
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, 8, .plain)
    guard rounded > 0, rounded * 100_000_000 <= Decimal(Int64.max) else {
      throw MarketDataError.invalid("Ein JSON-Kurs überschreitet den unterstützten Wertebereich.")
    }
    func auxiliaryPrice(_ rows: [Any]?) throws -> String? {
      guard let rows else { return nil }
      if rows[index] is NSNull { return "0" }
      let parsed = try jsonOriginalPrice(rows[index])
      guard let value = parsed.0 else {
        if let string = rows[index] as? String, ["N/A", "null", "NaN", "."].contains(string) {
          return nil
        }
        throw MarketDataError.invalid("Ein JSON-Tageshoch oder -tief ist ungültig.")
      }
      let product = try boundedJSONProduct(value, factor)
      guard let scaled = quoteValue(NSDecimalNumber(decimal: product)) else {
        throw MarketDataError.invalid(
          "Ein JSON-Tageshoch oder -tief liegt außerhalb des unterstützten Bereichs.")
      }
      if parsed.1 { truncatedStrings += 1 }
      return scaled
    }
    do {
      var volume: String?
      if let volumes {
        if volumes[index] is NSNull {
          volume = "0"
        } else if let string = volumes[index] as? String, let integer = Int64(string) {
          volume = integer == -1 ? nil : String(integer)
        } else if volumes[index] is String, var number = quoteDecimal(volumes[index]) {
          var integer = Decimal()
          NSDecimalRound(&integer, &number, 0, .plain)
          guard integer >= 0, integer <= Decimal(Int64.max) else {
            throw MarketDataError.invalid("Ein JSON-Handelsvolumen ist ungültig.")
          }
          volume = NSDecimalNumber(decimal: integer).stringValue
        } else {
          guard let parsed = quoteVolume(volumes[index], truncate: true) else {
            throw MarketDataError.invalid("Ein JSON-Handelsvolumen ist ungültig.")
          }
          volume = parsed
        }
      }
      let rowDetails = try LatestQuoteDetails(
        high: auxiliaryPrice(highs), low: auxiliaryPrice(lows), volume: volume)
      // The original provider inserts raw parser rows into a date-keyed TreeSet.
      // Its first row for a date wins, including all of that row's metadata.
      if prices[date] == nil {
        prices[date] = Price(date: date, value: NSDecimalNumber(decimal: rounded).stringValue)
        details[date] = rowDetails
      }
    } catch {
      skipped += 1
    }
  }
  try Task.checkCancellation()
  guard !prices.isEmpty || (allowEmpty && dates.isEmpty) else {
    throw MarketDataError.invalid("Die JSON-Pfade liefern keine gültigen Kurse.")
  }
  let ordered = prices.values.sorted { $0.date < $1.date }
  return QuoteResult(
    prices: ordered,
    warnings: (skipped > 0 ? ["\(skipped) unvollständige JSON-Kurszeilen wurden ausgelassen."] : [])
      + (truncatedStrings > 0
        ? [
          "\(truncatedStrings) Kursangaben wurden nach dem von PP gelesenen Zahlenpräfix interpretiert."
        ] : []),
    source: "JSON-Kursquelle",
    latestQuote: ordered.last.map {
      LatestQuote(price: $0, details: details[$0.date] ?? .init(), source: "JSON-Kursquelle")
    })
}

public func downloadJSONQuotes(for security: Security) async throws -> QuoteResult {
  try await downloadGenericQuotes(for: security, format: .json)
}
