// SPDX-License-Identifier: EPL-1.0
// Independent bounded selection; array rules verified against PP 0.90.0 / JsonPath 2.10.0.
import Foundation

private enum JSONStep {
  case key(String)
  case index(Int)
  case indices([Int])
  case slice(Int?, Int?)
  case wildcard
  case filter(QuoteFilter)
}

/// Explicit subset: root, fields, array indices/unions, two-bound slices,
/// wildcards and bounded filters. Recursive descent and functions are rejected.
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
        guard result.count <= 64 else {
          throw MarketDataError.invalid("Der JSON-Pfad ist zu tief verschachtelt.")
        }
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
      if characters[cursor] == "?" {
        cursor += 1
        guard cursor < characters.count, characters[cursor] == "(" else {
          throw MarketDataError.invalid("Ungültiger JSON-Filter.")
        }
        cursor += 1
        let start = cursor
        var depth = 1
        var quote: Character?
        var escaped = false
        while cursor < characters.count {
          let c = characters[cursor]
          if let q = quote {
            if escaped {
              escaped = false
            } else if c == "\\" {
              escaped = true
            } else if c == q {
              quote = nil
            }
          } else if c == "'" || c == "\"" {
            quote = c
          } else if c == "(" {
            depth += 1
          } else if c == ")" {
            depth -= 1
            if depth == 0 { break }
          }
          cursor += 1
        }
        guard depth == 0, quote == nil else {
          throw MarketDataError.invalid("Unvollständiger JSON-Filter.")
        }
        result.append(.filter(try parseQuoteFilter(String(characters[start..<cursor]))))
        cursor += 1
      } else if characters[cursor] == "'" || characters[cursor] == "\"" {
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
        let token = String(characters[start..<cursor]).trimmingCharacters(in: .whitespaces)
        func integer(_ value: String) throws -> Int {
          guard value.range(of: "^-?[0-9]+$", options: .regularExpression) != nil,
            let number = Int32(value)
          else { throw MarketDataError.invalid("Ungültiger Array-Index im JSON-Kurspfad.") }
          return Int(number)
        }
        if token == "*" {
          result.append(.wildcard)
        } else if token.contains(":") {
          let bounds = token.split(separator: ":", omittingEmptySubsequences: false).map(
            String.init)
          guard bounds.count == 2, !bounds.allSatisfy(\.isEmpty) else {
            throw MarketDataError.invalid(
              "JSON-Bereiche benötigen Anfang oder Ende; Schrittweiten werden nicht unterstützt.")
          }
          let lower = try bounds[0].isEmpty ? nil : integer(bounds[0])
          let upper = try bounds[1].isEmpty ? nil : integer(bounds[1])
          result.append(.slice(lower, upper))
        } else if token.contains(",") {
          let tokens = token.split(separator: ",", omittingEmptySubsequences: false)
          let indices = try tokens.map { try integer($0.trimmingCharacters(in: .whitespaces)) }
          result.append(.indices(indices))
        } else if let index = Int(token) {
          result.append(.index(index))
        } else {
          throw MarketDataError.invalid(
            "JSON-Filter und Funktionen werden noch nicht unterstützt.")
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

func jsonValues(_ value: Any, path: String) throws -> [Any] {
  var current: [Any] = [value]
  let exactKeys = path.contains("[?(")
  var filterBudget = 2_000_000
  var indefinite = false
  for step in try jsonSteps(path) {
    try Task.checkCancellation()
    var next: [Any] = []
    func append(_ item: Any) throws {
      guard next.count < 200_000 else {
        throw MarketDataError.invalid("Zu viele Ergebnisse im JSON-Kurspfad.")
      }
      next.append(item)
    }
    func appendArray(_ array: [Any]) throws {
      guard array.count <= 200_000 - next.count else {
        throw MarketDataError.invalid("Zu viele Ergebnisse im JSON-Kurspfad.")
      }
      next.append(contentsOf: array)
    }
    for (position, item) in current.enumerated() {
      if position % 1024 == 0 { try Task.checkCancellation() }
      switch step {
      case .key(let key):
        if let dictionary = item as? [String: Any] {
          let found = exactKeys ? exactJSONKeyValue(dictionary, key: key) : dictionary[key]
          if exactKeys && !indefinite && found == nil {
            throw MarketDataError.invalid("Ein JSON-Feld vor dem Filter fehlt.")
          }
          try append(found ?? NSNull())
        } else {
          if exactKeys && !indefinite {
            throw MarketDataError.invalid("JSON-Feldzugriff benötigt ein Objekt.")
          }
          try append(NSNull())
        }
      case .index(let index):
        if let array = item as? [Any] {
          let actual = index < 0 ? array.count + index : index
          if array.indices.contains(actual) {
            try append(array[actual])
          } else if !exactKeys || indefinite {
            try append(NSNull())
          }
        } else {
          if exactKeys && !indefinite {
            throw MarketDataError.invalid("JSON-Indexzugriff benötigt ein Array.")
          }
          try append(NSNull())
        }
      case .indices(let indices):
        guard let array = item as? [Any] else { continue }
        for index in indices {
          let actual = index < 0 ? array.count + index : index
          if array.indices.contains(actual) { try append(array[actual]) }
        }
      case .slice(let from, let to):
        guard let array = item as? [Any], !array.isEmpty else { continue }
        let count = array.count
        let lower: Int
        let upper: Int
        if let from, let to {
          // Jayway two-bound slices use raw signed endpoints and resolve each negative
          // index from the end. Skipping indices below -count avoids huge empty loops.
          lower = max(-count, from)
          upper = min(count, to)
        } else if let from {
          lower = max(0, from < 0 ? count + from : from)
          upper = count
        } else {
          lower = 0
          upper = min(count, to! < 0 ? count + to! : to!)
        }
        guard lower < upper else { continue }
        for index in lower..<upper {
          if index % 1024 == 0 { try Task.checkCancellation() }
          let actual = index < 0 ? count + index : index
          try append(array[actual])
        }
      case .filter(let predicate):
        if let array = item as? [Any] {
          for (index, candidate) in array.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            if try matchQuoteFilter(predicate, item: candidate, budget: &filterBudget) {
              try append(candidate)
            }
          }
        } else if item is [String: Any] {
          if try matchQuoteFilter(predicate, item: item, budget: &filterBudget) { try append(item) }
        } else if !indefinite {
          throw MarketDataError.invalid("JSON-Filter benötigt ein Objekt oder Array.")
        }
      case .wildcard:
        if let array = item as? [Any] {
          try appendArray(array)
        } else if let dictionary = item as? [String: Any] {
          guard dictionary.count <= 200_000 - next.count else {
            throw MarketDataError.invalid("Zu viele Ergebnisse im JSON-Kurspfad.")
          }
          try appendArray(dictionary.keys.sorted().compactMap { dictionary[$0] })
        }
      }
    }
    switch step {
    case .indices, .slice, .filter, .wildcard: indefinite = true
    default: break
    }
    guard next.count <= 200_000 else {
      throw MarketDataError.invalid("Zu viele Ergebnisse im JSON-Kurspfad.")
    }
    current = next
  }
  try Task.checkCancellation()
  return current
}
