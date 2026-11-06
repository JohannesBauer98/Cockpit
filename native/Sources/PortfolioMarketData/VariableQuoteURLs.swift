import Foundation
import PortfolioCore

public enum VariableQuoteURLKind: String, Sendable { case literal, page, date }
public enum VariableQuoteURLExhaustion: String, Sendable { case complete, requestLimit, scanLimit }

private enum URLPart: Sendable {
  case literal(String)
  case today(String, String)
  case date(String)
  case page
}
private func variableError(_ message: String) -> MarketDataError {
  .invalid("Variable Kurs-URL: " + message)
}
private var utcCalendar: Calendar {
  var c = Calendar(identifier: .gregorian)
  c.timeZone = TimeZone(secondsFromGMT: 0)!
  return c
}
private func parseVariableDay(_ day: String) throws -> Date {
  guard day.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else {
    throw variableError("Ungültiges Datum.")
  }
  let parts = day.split(separator: "-").compactMap { Int($0) }
  guard parts.count == 3, (1...9999).contains(parts[0]),
    let date = utcCalendar.date(
      from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
  else { throw variableError("Ungültiges Datum.") }
  let c = utcCalendar.dateComponents([.year, .month, .day], from: date)
  guard c.year == parts[0], c.month == parts[1], c.day == parts[2] else {
    throw variableError("Ungültiges Datum.")
  }
  return date
}
private func formatVariableDay(_ date: Date, _ pattern: String) throws -> String {
  let c = utcCalendar.dateComponents([.era, .year, .month, .day], from: date)
  guard c.era == 1, let year = c.year, (1...9999).contains(year) else {
    throw variableError("Jahr außerhalb des unterstützten Bereichs 1 bis 9999.")
  }
  let chars = Array(pattern)
  var i = 0
  var result = ""
  while i < chars.count {
    let ch = chars[i]
    if ch == "'" {
      if i + 1 < chars.count && chars[i + 1] == "'" {
        result += "'"
        i += 2
        continue
      }
      i += 1
      var closed = false
      while i < chars.count {
        if chars[i] == "'" {
          if i + 1 < chars.count && chars[i + 1] == "'" {
            result += "'"
            i += 2
            continue
          }
          i += 1
          closed = true
          break
        }
        result.append(chars[i])
        i += 1
      }
      guard closed else { throw variableError("Nicht geschlossene Format-Zeichenkette.") }
    } else if ch.isLetter {
      var end = i + 1
      while end < chars.count && chars[end] == ch { end += 1 }
      let count = end - i
      let value: Int
      switch ch {
      case "y" where count == 4: value = c.year!
      case "M" where count == 1 || count == 2: value = c.month!
      case "d" where count == 1 || count == 2: value = c.day!
      case "Q" where count == 1 || count == 2: value = (c.month! - 1) / 3 + 1
      default: throw variableError("Nicht unterstütztes Datumsformat \(pattern).")
      }
      result += String(format: "%0*d", count, value)
      i = end
    } else {
      result.append(ch)
      i += 1
    }
  }
  return result
}
private func shiftedVariableDay(_ date: Date, _ period: String) throws -> Date {
  if period.isEmpty { return date }
  let pattern = #"^(-)?P(?:(-?[0-9]+)Y)?(?:(-?[0-9]+)M)?(?:(-?[0-9]+)W)?(?:(-?[0-9]+)D)?$"#
  let re = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
  guard let m = re.firstMatch(in: period, range: NSRange(period.startIndex..., in: period)),
    m.range.length == period.utf16.count
  else { throw variableError("Ungültiger Zeitraum.") }
  func group(_ i: Int) -> String? { Range(m.range(at: i), in: period).map { String(period[$0]) } }
  guard (2...5).contains(where: { group($0) != nil }) else {
    throw variableError("Ungültiger Zeitraum.")
  }
  let rawNumbers = (2...5).map { group($0) }
  guard rawNumbers.allSatisfy({ $0 == nil || Int($0!) != nil }) else {
    throw variableError("Zeitraum zu groß.")
  }
  let nums = rawNumbers.map { $0.flatMap(Int.init) ?? 0 }
  guard nums.allSatisfy({ $0 >= -100_000 && $0 <= 100_000 }) else {
    throw variableError("Zeitraum zu groß.")
  }
  let sign = group(1) == nil ? 1 : -1
  guard
    let byMonth = utcCalendar.date(
      byAdding: .month, value: sign * (nums[0] * 12 + nums[1]), to: date),
    let shifted = utcCalendar.date(
      byAdding: .day, value: sign * (nums[2] * 7 + nums[3]), to: byMonth)
  else { throw variableError("Zeitraum außerhalb des Kalenders.") }
  let year = utcCalendar.dateComponents([.era, .year], from: shifted)
  guard year.era == 1, let n = year.year, (1...9999).contains(n) else {
    throw variableError("Jahr außerhalb des unterstützten Bereichs 1 bis 9999.")
  }
  return shifted
}

/// Pure, bounded PP-style template plan; unsupported syntax is rejected explicitly.
public struct VariableQuoteURLPlan: Sendable {
  public let kind: VariableQuoteURLKind
  public let maxFailedAttempts: Int
  fileprivate let parts: [URLPart]
  fileprivate let today: Date
  fileprivate let latestHistory: Date?
  fileprivate let requestLimit: Int
  fileprivate let scanLimit: Int
  public init(
    template: String, security: Security, today: String, locale: String = "de_DE",
    maxRequests: Int = 1000, maxScannedDays: Int = 200_000
  ) throws {
    guard template.utf8.count <= 8192, maxRequests > 0, maxRequests <= 10_000, maxScannedDays > 0,
      maxScannedDays <= 500_000
    else { throw variableError("Ungültige Begrenzung oder zu lange Vorlage.") }
    guard locale == "de_DE" || locale == "de" else {
      throw variableError("Nicht unterstützte Locale.")
    }
    let current = try parseVariableDay(today)
    var parts: [URLPart] = []
    var rest = template[...]
    var mode: VariableQuoteURLKind = .literal
    var count = 0
    while let open = rest.firstIndex(of: "{") {
      guard let close = rest[open...].firstIndex(of: "}") else {
        throw variableError("Nicht geschlossenes Makro.")
      }
      let prefix = String(rest[..<open])
      if !prefix.isEmpty { parts.append(.literal(prefix)) }
      let macro = String(rest[rest.index(after: open)..<close])
      count += 1
      guard count <= 64 else { throw variableError("Zu viele Makros.") }
      if macro == "PAGE" {
        guard mode != .date else {
          throw variableError("PAGE und DATE dürfen nicht kombiniert werden.")
        }
        mode = .page
        parts.append(.page)
      } else if macro.hasPrefix("DATE:") {
        guard mode != .page else {
          throw variableError("PAGE und DATE dürfen nicht kombiniert werden.")
        }
        let pattern = String(macro.dropFirst(5))
        guard !pattern.isEmpty else { throw variableError("Leeres Datumsformat.") }
        let week = try (0..<7).map {
          try formatVariableDay(
            utcCalendar.date(byAdding: .day, value: $0, to: parseVariableDay("2016-01-01"))!,
            pattern)
        }
        guard Set(week).count <= 2 else {
          throw variableError("DATE-Format ist tagesgenau und wird von PP nicht unterstützt.")
        }
        mode = .date
        parts.append(.date(pattern))
      } else if macro == "TODAY" || macro.hasPrefix("TODAY:") {
        let args = macro.split(separator: ":", omittingEmptySubsequences: false)
        guard args.count <= 3 else { throw variableError("Ungültiges TODAY-Makro.") }
        let pattern = args.count > 1 && !args[1].isEmpty ? String(args[1]) : "yyyy-MM-dd"
        let period = args.count > 2 ? String(args[2]) : ""
        let day = try shiftedVariableDay(current, period)
        if pattern != "unixtime" { _ = try formatVariableDay(day, pattern) }
        parts.append(.today(pattern, period))
      } else {
        let value: String?
        switch macro {
        case "ISIN": value = security.isin
        case "WKN": value = security.wkn
        case "TICKER": value = security.ticker
        case "CURRENCY": value = security.currency
        default: throw variableError("Unbekanntes Makro \(macro).")
        }
        guard let value, !value.isEmpty else { throw variableError("Wert für \(macro) fehlt.") }
        parts.append(.literal(value))
      }
      rest = rest[rest.index(after: close)...]
    }
    guard !rest.contains("}") else { throw variableError("Ungültige Makro-Klammer.") }
    if !rest.isEmpty { parts.append(.literal(String(rest))) }
    let dates = mode == .date ? try security.prices.map { try parseVariableDay($0.date) } : []
    self.kind = mode
    self.parts = parts
    self.today = current
    self.latestHistory = dates.max()
    self.requestLimit = maxRequests
    self.scanLimit = maxScannedDays
    if mode == .date {
      let start = try parseVariableDay("2016-01-01")
      var previous: String?
      var unique = 0
      for offset in 0..<366 {
        let day = utcCalendar.date(byAdding: .day, value: offset, to: start)!
        let value = try Self.render(parts, day: day, today: current, page: 1)
        if value != previous {
          unique += 1
          previous = value
        }
      }
      maxFailedAttempts = Int(ceil(100.0 * Double(unique) / 366.0))
    } else {
      maxFailedAttempts = 0
    }
  }
  fileprivate static func render(_ parts: [URLPart], day: Date, today: Date, page: Int) throws
    -> String
  {
    var result = ""
    for part in parts {
      switch part {
      case .literal(let value): result += value
      case .page: result += String(page)
      case .date(let pattern): result += try formatVariableDay(day, pattern)
      case .today(let pattern, let period):
        let shifted = try shiftedVariableDay(today, period)
        result +=
          pattern == "unixtime"
          ? String(Int64(shifted.timeIntervalSince1970)) : try formatVariableDay(shifted, pattern)
      }
      guard result.utf8.count <= 8192 else { throw variableError("Expandierte URL ist zu lang.") }
    }
    return result
  }
  public func makeIterator() -> VariableQuoteURLIterator { VariableQuoteURLIterator(plan: self) }
}

public struct VariableQuoteURLIterator: Sendable {
  fileprivate let plan: VariableQuoteURLPlan
  private var cursor: Date?
  private var previous: String?
  private var emitted = 0
  private var scanned = 0
  public private(set) var exhaustionReason: VariableQuoteURLExhaustion?
  fileprivate init(plan: VariableQuoteURLPlan) {
    self.plan = plan
    self.cursor = plan.latestHistory ?? plan.today
  }
  public mutating func next() throws -> String? {
    if exhaustionReason != nil { return nil }
    try Task.checkCancellation()
    if plan.kind == .literal && emitted > 0 {
      exhaustionReason = .complete
      return nil
    }
    if plan.kind == .date && plan.latestHistory != nil && cursor.map({ $0 > plan.today }) == true {
      exhaustionReason = .complete
      return nil
    }
    if plan.kind != .date && emitted >= plan.requestLimit {
      exhaustionReason = .requestLimit
      return nil
    }
    if plan.kind == .literal {
      emitted += 1
      return try VariableQuoteURLPlan.render(
        plan.parts, day: plan.today, today: plan.today, page: 1)
    }
    if plan.kind == .page {
      emitted += 1
      return try VariableQuoteURLPlan.render(
        plan.parts, day: plan.today, today: plan.today, page: emitted)
    }
    while let day = cursor {
      try Task.checkCancellation()
      if plan.latestHistory != nil && day > plan.today {
        exhaustionReason = .complete
        return nil
      }
      if scanned >= plan.scanLimit {
        exhaustionReason = .scanLimit
        return nil
      }
      scanned += 1
      cursor = utcCalendar.date(byAdding: .day, value: plan.latestHistory == nil ? -1 : 1, to: day)
      let url = try VariableQuoteURLPlan.render(plan.parts, day: day, today: plan.today, page: 1)
      if url != previous {
        if emitted >= plan.requestLimit {
          exhaustionReason = .requestLimit
          return nil
        }
        previous = url
        emitted += 1
        return url
      }
    }
    exhaustionReason = .complete
    return nil
  }
}
