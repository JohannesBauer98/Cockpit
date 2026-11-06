import CoreFoundation
import Foundation

enum FilterValue {
  case missing, null
  case bool(Bool)
  case number(Decimal, String)
  case string(String)
  case object
}
indirect enum QuoteFilter {
  case exists([String], Bool)
  case compare([String], String, FilterValue)
  case and(QuoteFilter, QuoteFilter)
  case or(QuoteFilter, QuoteFilter)
}
private func filterError(_ message: String) -> MarketDataError {
  .invalid("JSON-Filter: " + message)
}
private func safeNumber(_ raw: String) throws -> Decimal {
  guard raw.range(of: #"^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$"#, options: .regularExpression) != nil
  else { throw filterError("Zahlenformat nicht unterstützt.") }
  let digits = raw.filter(\.isNumber).drop(while: { $0 == "0" })
  let fractionalDigits =
    raw.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count ?? 0
  guard digits.count <= 15, fractionalDigits <= 30,
    let n = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))
  else { throw filterError("Zahl überschreitet die sicher geprüfte Präzision.") }
  return n
}
/// Reject potential Foundation number/key normalization before JSON deserialization.
func validateFilterJSON(_ data: Data) throws {
  guard let text = String(data: data, encoding: .utf8), text.utf8.count <= 20 * 1024 * 1024 else {
    throw filterError("Ungültige JSON-Eingabe.")
  }
  let chars = Array(text.utf8)
  var i = 0
  var quoted = false
  var escaped = false
  while i < chars.count {
    if i % 4096 == 0 { try Task.checkCancellation() }
    let b = chars[i]
    guard b < 128 else {
      throw filterError("Unicode in gefilterten JSON-Daten wird noch nicht unterstützt.")
    }
    if quoted {
      if escaped {
        if [98, 102, 110, 114, 116, 117].contains(b) {
          throw filterError(
            "Unicode- und Steuerzeichen-Escapes in gefilterten JSON-Daten werden noch nicht unterstützt."
          )
        }
        escaped = false
      } else if b == 92 {
        escaped = true
      } else if b == 34 {
        quoted = false
      }
      i += 1
      continue
    }
    if b == 34 {
      quoted = true
      i += 1
      continue
    }
    if b == 45 || (48...57).contains(b) {
      let start = i
      i += 1
      while i < chars.count
        && ((48...57).contains(chars[i]) || [43, 45, 46, 69, 101].contains(chars[i]))
      { i += 1 }
      _ = try safeNumber(String(decoding: chars[start..<i], as: UTF8.self))
      continue
    }
    i += 1
  }
}
private struct FilterParser {
  let chars: [Character]
  var i = 0
  var tokens = 0
  var depth = 0
  mutating func space() { while i < chars.count && chars[i].isWhitespace { i += 1 } }
  mutating func accept(_ text: String) -> Bool {
    space()
    let a = Array(text)
    guard i + a.count <= chars.count && Array(chars[i..<i + a.count]) == a else { return false }
    i += a.count
    tokens += 1
    return true
  }
  mutating func literal() throws -> String {
    space()
    guard i < chars.count, chars[i] == "'" || chars[i] == "\"" else {
      throw filterError("Zeichenkette erwartet.")
    }
    let quote = chars[i]
    i += 1
    var s = ""
    while i < chars.count {
      let c = chars[i]
      i += 1
      if c == quote {
        guard s.utf8.count <= 1024 else { throw filterError("Zeichenkette zu lang.") }
        return s
      }
      if c == "\\" {
        guard i < chars.count && (chars[i] == quote || chars[i] == "\\") else {
          throw filterError("Escape nicht unterstützt.")
        }
        s.append(chars[i])
        i += 1
      } else {
        guard let byte = c.asciiValue, byte >= 32 else {
          throw filterError("Unicode und Steuerzeichen im Filter werden nicht unterstützt.")
        }
        s.append(c)
      }
    }
    throw filterError("Zeichenkette nicht geschlossen.")
  }
  mutating func path() throws -> [String] {
    guard accept("@") else { throw filterError("Relativer Pfad erwartet.") }
    var result: [String] = []
    while true {
      if accept(".") {
        let start = i
        while i < chars.count
          && (chars[i].asciiValue != nil
            && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_" || chars[i] == "-"))
        { i += 1 }
        guard i > start else { throw filterError("Feldname erwartet.") }
        result.append(String(chars[start..<i]))
      } else if accept("[") {
        let key = try literal()
        guard accept("]") else { throw filterError("Feldklammer fehlt.") }
        result.append(key)
      } else {
        break
      }
      guard result.count <= 16 else { throw filterError("Pfad zu tief.") }
    }
    guard !result.isEmpty else { throw filterError("Feldname fehlt.") }
    return result
  }
  mutating func value() throws -> FilterValue {
    space()
    if i < chars.count && (chars[i] == "'" || chars[i] == "\"") { return .string(try literal()) }
    if accept("true") { return .bool(true) }
    if accept("false") { return .bool(false) }
    if accept("null") { return .null }
    space()
    let start = i
    while i < chars.count
      && (chars[i].isNumber || chars[i] == "-" || chars[i] == "." || chars[i] == "e"
        || chars[i] == "E" || chars[i] == "+")
    { i += 1 }
    guard i > start else { throw filterError("Vergleichswert erwartet.") }
    let raw = String(chars[start..<i])
    return .number(try safeNumber(raw), raw)
  }
  mutating func primary() throws -> QuoteFilter {
    depth += 1
    defer { depth -= 1 }
    guard depth <= 16 && tokens <= 128 else { throw filterError("Ausdruck zu komplex.") }
    if accept("(") {
      let x = try or()
      guard accept(")") else { throw filterError("Klammer fehlt.") }
      return x
    }
    let negated = accept("!")
    let key = try path()
    if negated { return .exists(key, false) }
    for op in ["==", "!=", ">=", "<=", ">", "<"] {
      if accept(op) { return .compare(key, op, try value()) }
    }
    return .exists(key, true)
  }
  mutating func and() throws -> QuoteFilter {
    var x = try primary()
    while accept("&&") { x = .and(x, try primary()) }
    return x
  }
  mutating func or() throws -> QuoteFilter {
    var x = try and()
    while accept("||") { x = .or(x, try and()) }
    return x
  }
}
func parseQuoteFilter(_ text: String) throws -> QuoteFilter {
  guard text.utf8.allSatisfy({ $0 < 128 && ($0 >= 32 || [9, 10, 13].contains($0)) }) else {
    throw filterError("Unicode oder Steuerzeichen im Ausdruck werden nicht unterstützt.")
  }
  guard text.utf8.count <= 2048 else { throw filterError("Ausdruck zu lang.") }
  var p = FilterParser(chars: Array(text))
  let result = try p.or()
  p.space()
  guard p.i == p.chars.count && p.tokens <= 128 else {
    throw filterError("Nicht unterstützter Ausdruck.")
  }
  return result
}
private func filterValue(_ item: Any, _ path: [String]) throws -> FilterValue {
  var value: Any = item
  for key in path {
    guard let dict = value as? [String: Any], let next = dict[key] else { return .missing }
    value = next
  }
  if value is NSNull { return .null }
  if let n = value as? NSNumber {
    if CFGetTypeID(n) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
    return .number(try safeNumber(n.stringValue), n.stringValue)
  }
  if let s = value as? String { return .string(s) }
  return .object
}
func matchQuoteFilter(_ filter: QuoteFilter, item: Any, budget: inout Int) throws -> Bool {
  guard budget > 0 else { throw filterError("Zu viele Filteroperationen.") }
  budget -= 1
  switch filter {
  case .and(let a, let b):
    return try matchQuoteFilter(a, item: item, budget: &budget)
      && matchQuoteFilter(b, item: item, budget: &budget)
  case .or(let a, let b):
    return try matchQuoteFilter(a, item: item, budget: &budget)
      || matchQuoteFilter(b, item: item, budget: &budget)
  case .exists(let path, let want):
    if case .missing = try filterValue(item, path) { return !want }
    return want
  case .compare(let path, let op, let expected):
    let actual = try filterValue(item, path)
    var equal = false
    var comparison: Int?
    switch (actual, expected) {
    case (.missing, .null), (.null, .null): equal = true
    case (.bool(let a), .bool(let b)): equal = a == b
    case (.number(let a, _), .number(let b, _)):
      equal = a == b
      comparison = a < b ? -1 : a > b ? 1 : 0
    case (.string(let a), .string(let b)):
      equal = a == b
      comparison = a < b ? -1 : a > b ? 1 : 0
    case (.number(let a, _), .string(let b)):
      if b.range(of: #"^-?[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil {
        let significant = b.filter(\.isNumber).drop(while: { $0 == "0" })
        let fractionalDigits =
          b.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count ?? 0
        guard significant.count <= 15, fractionalDigits <= 30,
          let n = Decimal(string: b, locale: Locale(identifier: "en_US_POSIX"))
        else { throw filterError("Numerische Zeichenkette überschreitet die sichere Präzision.") }
        equal = a == n
      } else if b.range(of: #"^-?[0-9]+(?:\.[0-9]+)?[eE][+-]?[0-9]+$"#, options: .regularExpression)
        != nil
      {
        throw filterError("Exponenten in numerischen Zeichenketten werden nicht unterstützt.")
      }
    case (.string(let a), .number(let value, let b)):
      let originalNumberText = value == 0 && b.hasPrefix("-") ? String(b.dropFirst()) : b
      equal = a == originalNumberText
    default: break
    }
    switch op {
    case "==": return equal
    case "!=": return !equal
    case "<": return comparison.map { $0 < 0 } ?? false
    case "<=": return comparison.map { $0 <= 0 } ?? false
    case ">": return comparison.map { $0 > 0 } ?? false
    case ">=": return comparison.map { $0 >= 0 } ?? false
    default: throw filterError("Vergleich nicht unterstützt.")
    }
  }
}
