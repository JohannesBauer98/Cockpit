import Foundation
import PortfolioCore

private enum JSONStep {
  case key(String)
  case index(Int)
  case wildcard
}

/// The supported JSONPath subset is explicit: root, fields, array indices and
/// wildcards. Unsupported expressions fail before any prices are changed.
private func jsonSteps(_ path: String) throws -> [JSONStep] {
  let characters = Array(path)
  guard characters.first == "$", characters.count <= 2048 else {
    throw MarketDataError.invalid("JSON-Pfade müssen mit $ beginnen.")
  }
  var cursor = 1
  var result: [JSONStep] = []
  while cursor < characters.count {
    if characters[cursor] == "." {
      cursor += 1
      if cursor < characters.count, characters[cursor] == "*" {
        result.append(.wildcard)
        cursor += 1
        continue
      }
      let start = cursor
      while cursor < characters.count,
        characters[cursor].isLetter || characters[cursor].isNumber || characters[cursor] == "_"
          || characters[cursor] == "-"
      { cursor += 1 }
      guard cursor > start else {
        throw MarketDataError.invalid(
          "Dieser JSON-Pfad benötigt eine noch nicht unterstützte Suchoperation.")
      }
      result.append(.key(String(characters[start..<cursor])))
    } else if characters[cursor] == "[" {
      cursor += 1
      guard cursor < characters.count else {
        throw MarketDataError.invalid("Unvollständiger JSON-Pfad.")
      }
      if characters[cursor] == "'" || characters[cursor] == "\"" {
        let quote = characters[cursor]
        cursor += 1
        var key = ""
        var closed = false
        while cursor < characters.count {
          let character = characters[cursor]
          cursor += 1
          if character == quote {
            closed = true
            break
          }
          if character == "\\" {
            guard cursor < characters.count,
              characters[cursor] == quote || characters[cursor] == "\\"
            else {
              throw MarketDataError.invalid("Nicht unterstützte Escape-Sequenz im JSON-Pfad.")
            }
            key.append(characters[cursor])
            cursor += 1
          } else {
            key.append(character)
          }
        }
        guard closed else { throw MarketDataError.invalid("Unvollständiger JSON-Feldname.") }
        result.append(.key(key))
      } else {
        let start = cursor
        while cursor < characters.count, characters[cursor] != "]" { cursor += 1 }
        let token = String(characters[start..<cursor])
        if token == "*" {
          result.append(.wildcard)
        } else if let index = Int(token) {
          result.append(.index(index))
        } else {
          throw MarketDataError.invalid(
            "JSON-Filter, Slices und Funktionen werden noch nicht unterstützt.")
        }
      }
      guard cursor < characters.count, characters[cursor] == "]" else {
        throw MarketDataError.invalid("Unvollständiger JSON-Pfad.")
      }
      cursor += 1
    } else {
      throw MarketDataError.invalid("Nicht unterstützte JSON-Pfadsyntax.")
    }
    guard result.count <= 64 else {
      throw MarketDataError.invalid("Der JSON-Pfad ist zu tief verschachtelt.")
    }
  }
  return result
}

private func jsonValues(_ value: Any, path: String) throws -> [Any] {
  var current: [Any] = [value]
  for step in try jsonSteps(path) {
    var next: [Any] = []
    for item in current {
      switch step {
      case .key(let key): next.append((item as? [String: Any])?[key] ?? NSNull())
      case .index(let index):
        if let array = item as? [Any] {
          let actual = index < 0 ? array.count + index : index
          next.append(array.indices.contains(actual) ? array[actual] : NSNull())
        } else {
          next.append(NSNull())
        }
      case .wildcard:
        if let array = item as? [Any] {
          next.append(contentsOf: array)
        } else if let dictionary = item as? [String: Any] {
          next.append(contentsOf: dictionary.keys.sorted().compactMap { dictionary[$0] })
        }
      }
    }
    guard next.count <= 200_000 else {
      throw MarketDataError.invalid("Zu viele Ergebnisse im JSON-Kurspfad.")
    }
    current = next
  }
  return current
}

private func jsonQuoteDate(
  _ value: Any, format: String?, timezone: TimeZone, locale: String, now: Date
) -> String? {
  if let value = value as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() { return nil }
  let text = (value as? String) ?? (value as? NSNumber)?.stringValue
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
  parser.dateFormat = "yyyy-MM-dd"
  return parser.string(from: date.addingTimeInterval(Double(offset)))
}

public func parseJSONQuotes(_ data: Data, properties: [String: String], now: Date = Date()) throws
  -> QuoteResult
{
  guard data.count <= 20 * 1024 * 1024,
    let datePath = properties["GENERIC-JSON-DATE"], let closePath = properties["GENERIC-JSON-CLOSE"]
  else {
    throw MarketDataError.invalid("Die JSON-Kursquelle benötigt einen Datums- und Schlusskurspfad.")
  }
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
  guard factorText.range(of: "^[0-9]+(\\.[0-9]+)?$", options: .regularExpression) != nil,
    let factor = Decimal(string: factorText), factor > 0,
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
  for index in dates.indices {
    let rawDate = dates[index]
    let close = closes[index]
    if let close = close as? NSNumber, CFGetTypeID(close) == CFBooleanGetTypeID() {
      skipped += 1
      continue
    }
    let text = (close as? String) ?? (close as? NSNumber)?.stringValue
    guard let text,
      text.range(of: "^[0-9]+(\\.[0-9]+)?([eE][+-]?[0-9]+)?$", options: .regularExpression) != nil,
      var value = Decimal(string: text), value > 0,
      let date = jsonQuoteDate(
        rawDate, format: format, timezone: timezone,
        locale: properties["GENERIC-JSON-DATE-LOCALE"] ?? "en_US_POSIX", now: now)
    else {
      skipped += 1
      continue
    }
    value *= factor
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, 8, .plain)
    guard rounded > 0, rounded * 100_000_000 <= Decimal(Int64.max) else {
      throw MarketDataError.invalid("Ein JSON-Kurs überschreitet den unterstützten Wertebereich.")
    }
    prices[date] = Price(date: date, value: NSDecimalNumber(decimal: rounded).stringValue)
    func auxiliaryPrice(_ rows: [Any]?) throws -> String? {
      guard let rows else { return nil }
      if rows[index] is NSNull { return "0" }
      guard let value = quoteDecimal(rows[index]),
        let scaled = quoteValue(NSDecimalNumber(decimal: value * factor))
      else {
        throw MarketDataError.invalid("Ein JSON-Tageshoch oder -tief ist ungültig.")
      }
      return scaled
    }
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
    details[date] = try .init(
      high: auxiliaryPrice(highs), low: auxiliaryPrice(lows), volume: volume)
  }
  guard !prices.isEmpty else {
    throw MarketDataError.invalid("Die JSON-Pfade liefern keine gültigen Kurse.")
  }
  let ordered = prices.values.sorted { $0.date < $1.date }
  return QuoteResult(
    prices: ordered,
    warnings: skipped > 0 ? ["\(skipped) unvollständige JSON-Kurszeilen wurden ausgelassen."] : [],
    source: "JSON-Kursquelle",
    latestQuote: ordered.last.map {
      LatestQuote(price: $0, details: details[$0.date] ?? .init(), source: "JSON-Kursquelle")
    })
}

public func downloadJSONQuotes(for security: Security) async throws -> QuoteResult {
  guard let url = security.feedUrl else {
    throw MarketDataError.invalid("Die JSON-Kursquelle benötigt eine HTTPS-Adresse.")
  }
  let data = try await downloadPublicQuoteDocument(url)
  return try parseJSONQuotes(data, properties: security.feedProperties ?? [:])
}
