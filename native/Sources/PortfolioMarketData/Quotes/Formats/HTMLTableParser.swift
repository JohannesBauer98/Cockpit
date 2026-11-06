// SPDX-License-Identifier: EPL-1.0
// Independent parser for recorded PP 0.90.0 HTMLTableQuoteFeed behavior.
import Foundation
import PortfolioCore

private enum HTMLQuoteField: Int, CaseIterable {
  case date, time, close, high, low
  var pattern: String {
    switch self {
    case .date: "^(Datum.*|Date.*)$"
    case .time: "^Zeit.*$"
    case .close: "^(Schluss.*|Schluß.*|Rücknahmepreis.*|Close.*|Zuletzt|.*[Pp]rice|akt. Kurs|Kurs|Dernier|.*vl.*|.*liquidative.*|[Cc]l[oô]ture)$"
    case .high: "^(Hoch.*|Tageshoch.*|Max.*|High.*|.*haut.*)$"
    case .low: "^(Tief.*|Tagestief.*|Low.*|.*bas.*)$"
    }
  }
}

private func htmlHeader(_ nodes: [XMLNode]) throws -> ([HTMLQuoteField: Int], Int) {
  var fields: [HTMLQuoteField: Int] = [:]
  var offset = 0
  for node in nodes {
    let text = (node.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let colspan = (node as? XMLElement)?.attribute(forName: "colspan")?.stringValue
    let width = colspan.flatMap(Int.init) ?? (colspan == nil ? 1 : 0)
    guard width > 0, width <= 512, offset <= 512 - width else {
      throw MarketDataError.invalid("Die HTML-Kurstabelle enthält eine ungültige Spaltenbreite.")
    }
    for field in HTMLQuoteField.allCases where fields[field] == nil {
      if text.range(of: field.pattern, options: .regularExpression) != nil {
        fields[field] = offset
        break
      }
    }
    offset += width
  }
  return (fields, offset)
}

private func htmlHeaderSpec(_ table: XMLNode, rows: [XMLNode]) throws
  -> (fields: [HTMLQuoteField: Int], width: Int, start: Int)
{
  for path in ["./thead/tr/th", "./thead/tr/td", "./tbody/tr/th|./tr/th"] {
    let nodes = try table.nodes(forXPath: path)
    if !nodes.isEmpty {
      let (fields, width) = try htmlHeader(nodes)
      if !fields.isEmpty { return (fields, width, 0) }
    }
  }
  for index in 0..<min(rows.count, 2) {
    let (fields, width) = try htmlHeader(rows[index].nodes(forXPath: "./td"))
    if !fields.isEmpty { return (fields, width, index + 1) }
  }
  return ([:], 0, 0)
}

private func htmlCaptured(_ text: String, _ pattern: String) -> [String]? {
  guard let regex = try? NSRegularExpression(pattern: pattern),
    let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
  else { return nil }
  return (1..<match.numberOfRanges).map {
    Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? ""
  }
}

private func htmlDay(_ year: Int, _ month: Int, _ day: Int) -> String? {
  guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
  let actual = calendar.dateComponents([.year, .month, .day], from: date)
  guard actual.year == year, actual.month == month, actual.day == day else { return nil }
  return String(format: "%04d-%02d-%02d", year, month, day)
}

private func htmlOriginalDate(_ text: String, year: Int) -> String? {
  func reduced(_ raw: String) -> Int {
    let number = Int(raw)!
    guard raw.count == 2 else { return number }
    let start = year - 80
    var result = (start / 100) * 100 + number
    if result < start { result += 100 }
    return result
  }
  if let p = htmlCaptured(text, #"^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})$"#) {
    return htmlDay(Int(p[0])!, Int(p[1])!, Int(p[2])!)
  }
  if let p = htmlCaptured(text, #"^([0-9]{1,2})\.([0-9]{1,2})\.([0-9]{2}|[0-9]{4})$"#) {
    return htmlDay(reduced(p[2]), Int(p[1])!, Int(p[0])!)
  }
  if let p = htmlCaptured(text, #"^([0-9]{4})\.([0-9]{1,2})\.([0-9]{1,2})\.$"#) {
    return htmlDay(Int(p[0])!, Int(p[1])!, Int(p[2])!)
  }
  if let p = htmlCaptured(text, #"^([0-9]{1,2})/([0-9]{1,2})/([0-9]{2}|[0-9]{4})$"#) {
    // PP tries US order first, then European order for a four-digit year.
    if let us = htmlDay(reduced(p[2]), Int(p[0])!, Int(p[1])!) { return us }
    return p[2].count == 4 ? htmlDay(Int(p[2])!, Int(p[1])!, Int(p[0])!) : nil
  }
  let formatter = DateFormatter()
  formatter.calendar = Calendar(identifier: .gregorian)
  formatter.timeZone = TimeZone(secondsFromGMT: 0)
  formatter.isLenient = false
  for (locale, formats) in [
    ("de_DE", ["d. MMM yyyy", "d. MMMM yyyy", "d. MMM. yyyy"]),
    ("en_US_POSIX", ["MMM d, yyyy", "MMM dd yyyy", "d MMM yyyy",
      "EEEE, MMMM dd, yyyyEEE, MMM dd, yyyy"]),
  ] {
    formatter.locale = Locale(identifier: locale)
    for format in formats {
      formatter.dateFormat = format
      if let date = formatter.date(from: text) {
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
      }
    }
  }
  return nil
}

private func htmlOriginalNumber(_ text: String, language: String) throws -> String? {
  let raw = String(String.UnicodeScalarView(text.unicodeScalars.filter {
    !CharacterSet.whitespacesAndNewlines.contains($0)
  }))
  let decimal: Character
  let grouping: Character
  if language == "de" { decimal = ","; grouping = "." }
  else if language == "en" { decimal = "."; grouping = "," }
  else if raw.contains("'") { decimal = "."; grouping = "'" }
  else {
    let dot = raw.lastIndex(of: ".")
    let comma = raw.lastIndex(of: ",")
    let german = comma != nil && (dot == nil || comma! > dot!)
    decimal = german ? "," : "."
    grouping = german ? "." : ","
  }
  var number = ""
  var fraction = false
  var hasDigit = false
  var consumed = raw.startIndex
  for character in raw {
    if character >= "0", character <= "9" {
      number.append(character); hasDigit = true
    } else if character == "-", number.isEmpty { number.append(character) }
    else if character == grouping, !fraction { continue }
    else if character == decimal, !fraction {
      if number.isEmpty || number == "-" { number += "0" }
      number += "."; fraction = true
    } else { break } // Original DecimalFormat accepts a numeric prefix.
    consumed = raw.index(after: consumed)
  }
  guard hasDigit else { return nil }
  // DecimalFormat recognizes uppercase E and an optional minus (not plus).
  // A malformed exponent is a suffix; a valid one must never be lost.
  if let exponent = htmlCaptured(String(raw[consumed...]), #"^E(-?[0-9]+)"#) {
    number += "E" + exponent[0]
  }
  return try floatingQuoteValue(number)
}

private struct HTMLExtractedQuote {
  var price: Price
  var details: LatestQuoteDetails
  var time: String?
  var order: Int
}

/// nil means no original-style header was recognized; the caller may use its
/// documented native custom-column/legacy fallback. Recognized but bad tables fail.
func parseOriginalHTMLTable(_ document: XMLDocument, now: Date) throws -> QuoteResult? {
  let language = (try document.nodes(forXPath: "//html/@lang").first?.stringValue) ?? ""
  let tables = try document.nodes(forXPath: "//table")
  guard tables.count <= 1000 else { throw MarketDataError.invalid("Zu viele HTML-Tabellen.") }
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .current
  let components = calendar.dateComponents([.year, .month, .day], from: now)
  let today = htmlDay(components.year!, components.month!, components.day!)!
  for table in tables {
    try Task.checkCancellation()
    let rows = try table.nodes(forXPath: "./tbody/tr|./tr")
    guard rows.count <= 200_000 else { throw MarketDataError.invalid("Zu viele HTML-Kurszeilen.") }
    let spec = try htmlHeaderSpec(table, rows: rows)
    guard spec.fields[.close] != nil,
      spec.fields[.date] != nil || spec.fields[.time] != nil, !rows.isEmpty
    else { continue }
    var extracted: [HTMLExtractedQuote] = []
    var skipped = 0
    for index in spec.start..<rows.count {
      if index % 1024 == 0 { try Task.checkCancellation() }
      let cells = try rows[index].nodes(forXPath: "./td").map {
        ($0.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      }
      guard cells.count == spec.width else { continue }
      let day: String?
      if let i = spec.fields[.date] { day = htmlOriginalDate(cells[i], year: components.year!) }
      else { day = today }
      var time: String?
      if let i = spec.fields[.time] {
        guard let parts = htmlCaptured(cells[i], #"^([01][0-9]|2[0-3]):([0-5][0-9])(?::([0-5][0-9])(?:\.([0-9]{1,9}))?)?$"#)
        else { skipped += 1; continue }
        time = parts[0] + ":" + parts[1] + ":" + (parts[2].isEmpty ? "00" : parts[2])
          + "." + parts[3].padding(toLength: 9, withPad: "0", startingAt: 0)
      }
      guard let day, let close = try htmlOriginalNumber(cells[spec.fields[.close]!], language: language),
        let value = Decimal(string: close), value > 0
      else { skipped += 1; continue }
      var invalid = false
      func auxiliary(_ field: HTMLQuoteField) throws -> String? {
        guard let i = spec.fields[field] else { return "0" }
        if cells[i] == "-" { return nil }
        guard let value = try htmlOriginalNumber(cells[i], language: language) else {
          invalid = true; return nil
        }
        return value
      }
      let details = try LatestQuoteDetails(high: auxiliary(.high), low: auxiliary(.low), volume: "0")
      if invalid { skipped += 1; continue }
      extracted.append(.init(price: Price(date: day, value: close), details: details, time: time, order: index))
    }
    guard !extracted.isEmpty else {
      throw MarketDataError.invalid("Die erste erkannte HTML-Kurstabelle enthält keine gültigen Kurse.")
    }
    extracted.sort {
      if $0.price.date != $1.price.date { return $0.price.date > $1.price.date }
      if let a = $0.time, let b = $1.time, a != b { return a > b }
      return $0.order < $1.order
    }
    var seen = Set<String>()
    let kept = extracted.filter { seen.insert($0.price.date).inserted }
    try Task.checkCancellation()
    return QuoteResult(prices: Array(kept.map(\.price).reversed()),
      warnings: skipped > 0 ? ["\(skipped) ungültige HTML-Kurszeilen wurden ausgelassen."] : [],
      source: "HTML-Kurstabelle",
      latestQuote: LatestQuote(price: kept[0].price, details: kept[0].details, source: "HTML-Kurstabelle"))
  }
  return nil
}
