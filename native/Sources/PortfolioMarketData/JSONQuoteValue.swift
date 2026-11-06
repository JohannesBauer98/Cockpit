import CoreFoundation
import Foundation

/// PP's JSON numeric strings use DecimalFormat("0.###", Locale.US): no
/// grouping, upper-case E exponent, and parsing stops at the first bad suffix.
func jsonOriginalPrice(_ raw: Any) throws -> (Decimal?, Bool) {
  if raw is NSNull { return (0, false) }
  if let n = raw as? NSNumber {
    if CFGetTypeID(n) == CFBooleanGetTypeID() { return (nil, false) }
    return (try boundedJSONDecimal(n.stringValue), false)
  }
  guard let s = raw as? String else { return (nil, false) }
  if ["N/A", "null", "NaN", "."].contains(s) { return (nil, false) }
  let pattern = #"^-?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:E-?[0-9]+)?"#
  guard let range = s.range(of: pattern, options: .regularExpression) else { return (nil, false) }
  return (try boundedJSONDecimal(String(s[range])), range.upperBound != s.endIndex)
}

/// Restrict precision and exponents before Foundation Decimal can round or underflow.
func boundedJSONDecimal(_ text: String) throws -> Decimal {
  guard text.utf8.count <= 128,
    text.range(
      of: #"^-?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"#, options: .regularExpression)
      != nil
  else { throw MarketDataError.invalid("Ungültige JSON-Kurszahl.") }
  let parts = text.lowercased().split(separator: "e", omittingEmptySubsequences: false)
  let mantissa = String(parts[0])
  let digits = mantissa.filter(\.isNumber).drop(while: { $0 == "0" })
  let fractional =
    mantissa.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count ?? 0
  let exponent = parts.count == 2 ? Int(parts[1]) : 0
  guard digits.count <= 28, fractional <= 30, let exponent, (-30...30).contains(exponent),
    let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), !value.isNaN
  else { throw MarketDataError.invalid("JSON-Kurszahl überschreitet die sichere Präzision.") }
  if value == 0 && digits.contains(where: { $0 != "0" }) {
    throw MarketDataError.invalid("JSON-Kurszahl ist zu klein.")
  }
  return value
}

/// Guard numeric tokens before JSONSerialization can silently round them.
func validateJSONQuoteNumbers(_ data: Data) throws {
  let bytes = [UInt8](data)
  var i = 0
  var quoted = false
  var escaped = false
  while i < bytes.count {
    if i % 4096 == 0 { try Task.checkCancellation() }
    let c = bytes[i]
    if quoted {
      if escaped {
        escaped = false
      } else if c == 92 {
        escaped = true
      } else if c == 34 {
        quoted = false
      }
      i += 1
      continue
    }
    if c == 34 {
      quoted = true
      i += 1
      continue
    }
    if c == 45 || (48...57).contains(c) {
      let start = i
      i += 1
      while i < bytes.count
        && ((48...57).contains(bytes[i]) || [43, 45, 46, 69, 101].contains(bytes[i]))
      { i += 1 }
      let token = String(decoding: bytes[start..<i], as: UTF8.self)
      if token.contains(".") || token.contains("e") || token.contains("E") {
        let mantissa = token.lowercased().split(separator: "e")[0]
        let significant = mantissa.filter(\.isNumber).drop(while: { $0 == "0" })
        let fractional =
          mantissa.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count
          ?? 0
        guard significant.count <= 15, fractional <= 15 else {
          throw MarketDataError.invalid(
            "Dezimalzahl im JSON überschreitet die geprüfte Typpräzision.")
        }
      }
      _ = try boundedJSONDecimal(token)
      continue
    }
    i += 1
  }
}

/// Keep the full product within Foundation Decimal's proven precision before
/// cent-independent eight-place quote rounding.
func boundedJSONProduct(_ a: Decimal, _ b: Decimal) throws -> Decimal {
  func digits(_ value: Decimal) -> Int {
    let text = NSDecimalNumber(decimal: value).stringValue.lowercased().split(separator: "e")[0]
    return text.filter(\.isNumber).drop(while: { $0 == "0" }).count
  }
  guard digits(a) + digits(b) <= 28 else {
    throw MarketDataError.invalid(
      "JSON-Kurs und Faktor überschreiten gemeinsam die sichere Präzision.")
  }
  let result = a * b
  guard !result.isNaN else {
    throw MarketDataError.invalid("JSON-Kurs kann nicht sicher skaliert werden.")
  }
  return result
}
