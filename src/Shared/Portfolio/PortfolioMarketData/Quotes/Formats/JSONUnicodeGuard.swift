import Foundation

/// Before Foundation's canonical-equivalent String keys can collapse, reject
/// colliding UTF-16 spellings and duplicate keys within the same JSON object.
/// Foundation and PP differ on which duplicate value wins.
func validateJSONUnicodeKeys(_ data: Data) throws {
  guard data.count <= 20 * 1024 * 1024, String(data: data, encoding: .utf8) != nil else {
    throw MarketDataError.invalid("Gefiltertes JSON ist nicht gültig UTF-8.")
  }
  var scanner = UnicodeKeyScanner(bytes: [UInt8](data))
  try scanner.value(depth: 0)
  scanner.space()
  guard scanner.offset == scanner.bytes.count else {
    throw MarketDataError.invalid("Ungültiges JSON.")
  }
}

private struct UnicodeKeyScanner {
  let bytes: [UInt8]
  var offset = 0
  var tokens = 0
  var keyCount = 0
  mutating func space() {
    while offset < bytes.count && [9, 10, 13, 32].contains(bytes[offset]) { offset += 1 }
  }
  mutating func take(_ byte: UInt8) -> Bool {
    space()
    guard offset < bytes.count, bytes[offset] == byte else { return false }
    offset += 1
    return true
  }
  mutating func string(decode: Bool) throws -> String? {
    space()
    guard offset < bytes.count, bytes[offset] == 34 else {
      throw MarketDataError.invalid("Ungültiger JSON-String.")
    }
    let start = offset
    offset += 1
    var escaped = false
    while offset < bytes.count {
      if offset % 4096 == 0 { try Task.checkCancellation() }
      let c = bytes[offset]
      offset += 1
      if escaped {
        escaped = false
        continue
      }
      if c == 92 {
        escaped = true
        continue
      }
      if c == 34 {
        if !decode { return nil }
        var fragment = Data([91])
        fragment.append(contentsOf: bytes[start..<offset])
        fragment.append(93)
        guard let array = try JSONSerialization.jsonObject(with: fragment) as? [String],
          let key = array.first
        else { throw MarketDataError.invalid("Ungültiger JSON-Schlüssel.") }
        return key
      }
      if c < 32 { throw MarketDataError.invalid("Ungültiges Steuerzeichen in JSON.") }
    }
    throw MarketDataError.invalid("Nicht geschlossener JSON-String.")
  }
  mutating func value(depth: Int) throws {
    tokens += 1
    guard depth <= 128, tokens <= 2_000_000 else {
      throw MarketDataError.invalid("Gefiltertes JSON ist zu komplex.")
    }
    if tokens % 1024 == 0 { try Task.checkCancellation() }
    space()
    guard offset < bytes.count else { throw MarketDataError.invalid("Unvollständiges JSON.") }
    switch bytes[offset] {
    case 123:
      offset += 1
      space()
      if take(125) { return }
      var seen: [String: [UInt16]] = [:]
      repeat {
        guard let key = try string(decode: true) else {
          throw MarketDataError.invalid("Ungültiger JSON-Schlüssel.")
        }
        keyCount += 1
        guard keyCount <= 200_000 else { throw MarketDataError.invalid("Zu viele JSON-Schlüssel.") }
        let exact = Array(key.utf16)
        if let existing = seen[key] {
          if existing != exact {
            throw MarketDataError.invalid(
              "JSON-Objekt enthält unterschiedlich kodierte, kanonisch gleiche Schlüssel; Filter abgebrochen."
            )
          }
          throw MarketDataError.invalid(
            "JSON-Objekt enthält doppelte Schlüssel; Filter abgebrochen.")
        }
        seen[key] = exact
        guard take(58) else { throw MarketDataError.invalid("JSON-Doppelpunkt fehlt.") }
        try value(depth: depth + 1)
        if take(125) { return }
        guard take(44) else { throw MarketDataError.invalid("Ungültige JSON-Objekttrennung.") }
      } while true
    case 91:
      offset += 1
      space()
      if take(93) { return }
      repeat {
        try value(depth: depth + 1)
        if take(93) { return }
        guard take(44) else { throw MarketDataError.invalid("Ungültige JSON-Arraytrennung.") }
      } while true
    case 34: _ = try string(decode: false)
    default:
      let start = offset
      while offset < bytes.count && ![9, 10, 13, 32, 44, 93, 125].contains(bytes[offset]) {
        offset += 1
      }
      guard offset > start else { throw MarketDataError.invalid("Ungültiger JSON-Wert.") }
    }
  }
}

func exactJSONKeyValue(_ dictionary: [String: Any], key: String) -> Any? {
  guard let index = dictionary.index(forKey: key),
    dictionary.keys[index].utf16.elementsEqual(key.utf16)
  else { return nil }
  return dictionary.values[index]
}
