import Foundation

public struct RiskMetrics: Codable, Sendable, Equatable {
  public var annualizedVolatilityPercent: Double?
  public var periodVolatilityPercent: Double?
  public var downsideDeviationPercent: Double?
  public var maxDrawdownPercent: Double?
  public var maxDrawdownStart: String?
  public var maxDrawdownEnd: String?
  public var longestDrawdownDays: Int?
  public var longestRecoveryDays: Int?
  public var observations: Int
  public var warnings: [String]
}
private func easterOffset(_ date: Date, _ year: Int) -> Int {
  let a = year % 19
  let b = year / 100
  let c = year % 100
  let d = b / 4
  let e = b % 4
  let f = (b + 8) / 25
  let g = (b - f + 1) / 3
  let h = (19 * a + b - d - g + 15) % 30
  let i = c / 4
  let k = c % 4
  let l = (32 + 2 * e + 2 * i - h - k) % 7
  let m = (a + 11 * h + 22 * l) / 451
  let month = (h + l - 7 * m + 114) / 31
  let day = (h + l - 7 * m + 114) % 31 + 1
  let easter = utcCalendar().date(from: DateComponents(year: year, month: month, day: day))!
  return Int(date.timeIntervalSince(easter) / 86400)
}
public func isMarketHoliday(_ day: String, calendar: String = "default") throws -> Bool {
  guard let date = parseDay(day) else { throw PortfolioCalculationError.invalidDate(day) }
  guard
    [
      "default", "minimum", "TARGET2", "de", "nyse", "euronext", "six", "asx", "lse", "sse", "tsx",
      "empty", "first-of-the-month",
    ].contains(calendar)
  else {
    throw PortfolioCalculationError.unsupported(
      "Handelskalender \(calendar) wird noch nicht unterstützt.")
  }
  let c = utcCalendar()
  let p = c.dateComponents([.year, .month, .day, .weekday], from: date)
  let y = p.year!
  let m = p.month!
  let d = p.day!
  let w = p.weekday!
  let offset = easterOffset(date, y)
  if calendar == "empty" { return false }
  if calendar == "first-of-the-month" { return d != 1 }
  if w == 1 || w == 7 { return true }
  func fixed(_ month: Int, _ date: Int) -> Bool { m == month && d == date }
  func observed(_ month: Int, _ dayNumber: Int, _ saturday: Int, _ sunday: Int) -> Bool {
    let original = c.date(from: DateComponents(year: y, month: month, day: dayNumber))!
    let weekday = c.component(.weekday, from: original)
    let shift = weekday == 7 ? saturday : weekday == 1 ? sunday : 0
    return selfSame(c.date(byAdding: .day, value: shift, to: original)!, date)
  }
  func selfSame(_ a: Date, _ b: Date) -> Bool { a == b }
  func nth(_ month: Int, _ weekday: Int, _ number: Int) -> Bool {
    m == month && w == weekday && ((d - 1) / 7 + 1 == number)
  }
  func last(_ month: Int, _ weekday: Int) -> Bool {
    m == month && w == weekday && d + 7 > (c.range(of: .day, in: .month, for: date)?.count ?? 31)
  }
  switch calendar {
  case "default":
    return fixed(1, 1) || offset == -2 || offset == 1 || fixed(5, 1) || fixed(12, 24)
      || fixed(12, 25) || fixed(12, 26)
  case "minimum": return fixed(1, 1) || offset == -2 || fixed(5, 1) || fixed(12, 25)
  case "TARGET2":
    return fixed(1, 1) || offset == -2 || offset == 1 || fixed(5, 1) || fixed(12, 25)
      || fixed(12, 26)
  case "de":
    return fixed(1, 1) || offset == -2 || offset == 1
      || (y <= 1999 && [39, 50, 60].contains(offset))
      || (offset == 50 && (y == 2007 || (2015...2021).contains(y))) || fixed(5, 1)
      || (fixed(6, 17) && (1954...1990).contains(y))
      || (fixed(10, 3) && ((1990...2000).contains(y) || (2014...2021).contains(y)))
      || (fixed(10, 31) && y == 2017) || (y <= 1994 && m == 11 && w == 4 && (16...22).contains(d))
      || fixed(12, 24) || fixed(12, 25) || fixed(12, 26) || fixed(12, 31)
  case "euronext":
    return fixed(1, 1) || offset == -2 || offset == 1 || fixed(5, 1) || fixed(12, 25)
      || fixed(12, 26)
  case "six":
    return fixed(1, 1) || (fixed(1, 2) && y != 2002) || offset == -2 || offset == 1 || fixed(5, 1)
      || (y != 2002 && [39, 50].contains(offset)) || (fixed(8, 1) && (y <= 2000 || y >= 2006))
      || fixed(12, 24) || fixed(12, 25) || fixed(12, 26) || fixed(12, 31)
      || (fixed(1, 3) && y == 2000)
  case "asx":
    return observed(1, 1, 2, 1) || observed(1, 26, 2, 1) || offset == -2 || offset == 1
      || fixed(4, 25) || nth(6, 2, 2) || observed(12, 25, 2, 2) || observed(12, 26, 2, 2)
  case "lse":
    return observed(1, 1, 2, 1) || offset == -2 || offset == 1
      || (nth(5, 2, 1) && y != 1995 && y != 2020)
      || (last(5, 2) && ![1977, 2002, 2012, 2022].contains(y)) || last(8, 2)
      || observed(12, 25, 2, 2) || observed(12, 26, 2, 2) || (y == 1973 && fixed(11, 14))
      || (y == 1977 && m == 6 && [6, 7].contains(d)) || (y == 1981 && fixed(7, 29))
      || ([1995, 2020].contains(y) && fixed(5, 8)) || (y == 1999 && fixed(12, 31))
      || (y == 2002 && m == 6 && [3, 4].contains(d)) || (y == 2011 && fixed(4, 29))
      || (y == 2012 && m == 6 && [4, 5].contains(d)) || (y == 2022 && m == 6 && [2, 3].contains(d))
      || (y == 2022 && fixed(9, 19)) || (y == 2023 && fixed(5, 8))
  case "sse":
    return fixed(1, 1) || offset == -2 || fixed(5, 1) || fixed(5, 21) || fixed(6, 20)
      || fixed(6, 29) || fixed(7, 16) || fixed(8, 15) || (m == 9 && [18, 19, 20].contains(d))
      || fixed(10, 12) || fixed(10, 31) || fixed(11, 1) || fixed(12, 8) || fixed(12, 25)
  case "tsx":
    let lastDay = c.range(of: .day, in: .month, for: date)?.count ?? 31
    let victoria = m == 5 && w == 2 && d + 7 <= lastDay && d + 14 > lastDay
    let boxing = c.date(from: DateComponents(year: y, month: 12, day: 26))!
    let bw = c.component(.weekday, from: boxing)
    let bs = bw == 2 ? 1 : bw == 7 || bw == 1 ? 2 : 0
    return observed(1, 1, 2, 1) || nth(2, 2, 3) || offset == -2 || victoria || observed(7, 1, 2, 1)
      || nth(8, 2, 1) || nth(9, 2, 1) || nth(10, 2, 2) || observed(12, 25, 2, 1)
      || c.date(byAdding: .day, value: bs, to: boxing)! == date
  case "nyse":
    return observed(1, 1, 0, 1) || (y >= 1998 && nth(1, 2, 3)) || nth(2, 2, 3) || offset == -2
      || last(5, 2) || (y >= 2022 && observed(6, 19, -1, 1)) || observed(7, 4, -1, 1)
      || nth(9, 2, 1) || nth(11, 5, 4) || observed(12, 25, -1, 1) || (y == 1994 && fixed(4, 27))
      || (y == 2001 && m == 9 && (11...14).contains(d)) || (y == 2004 && fixed(6, 11))
      || (y == 2007 && fixed(1, 2)) || (y == 2012 && m == 10 && (29...30).contains(d))
      || (y == 2018 && fixed(12, 5)) || (y == 2025 && fixed(1, 9))
  default:
    throw PortfolioCalculationError.unsupported(
      "Handelskalender \(calendar) wird noch nicht unterstützt.")
  }
}
public func isDefaultMarketHoliday(_ day: String) -> Bool { (try? isMarketHoliday(day)) ?? true }
public func calculateRisk(_ timeline: [TimelinePoint], calendar: String = "default") -> RiskMetrics
{
  func empty(_ message: String) -> RiskMetrics {
    RiskMetrics(
      annualizedVolatilityPercent: nil, periodVolatilityPercent: nil, downsideDeviationPercent: nil,
      maxDrawdownPercent: nil, maxDrawdownStart: nil, maxDrawdownEnd: nil, longestDrawdownDays: nil,
      longestRecoveryDays: nil, observations: 0, warnings: [message])
  }
  guard (try? isMarketHoliday("2000-01-03", calendar: calendar)) != nil else {
    return empty("Handelskalender \(calendar) wird nicht unterstützt.")
  }
  guard !timeline.isEmpty else { return empty("Keine tägliche Zeitreihe vorhanden.") }
  for i in timeline.indices {
    let p = timeline[i]
    guard let ret = p.returnPercent, ret.isFinite, p.value.isFinite, let date = parseDay(p.date)
    else { return empty("Eine vollständige tägliche Zeitreihe mit Renditen ist erforderlich.") }
    if i > 0 {
      guard let prev = parseDay(timeline[i - 1].date), date.timeIntervalSince(prev) == 86400 else {
        return empty("Eine vollständige tägliche Zeitreihe mit Renditen ist erforderlich.")
      }
    }
  }
  let start = timeline.firstIndex(where: { $0.value != 0 }) ?? timeline.count - 1
  var peak = 1 + timeline[start].returnPercent! / 100
  var bottom = peak
  var peakDate = timeline[start].date
  var bottomDate = peakDate
  var maxDD = 0.0
  var maxStart = peakDate
  var maxEnd = peakDate
  var longest = 0
  var recovery = 0
  func distance(_ a: String, _ b: String) -> Int {
    Int(parseDay(b)!.timeIntervalSince(parseDay(a)!) / 86400)
  }
  for i in start..<timeline.count {
    let p = timeline[i]
    let value = 1 + p.returnPercent! / 100
    let dd = distance(peakDate, p.date)
    let rec = distance(bottomDate, p.date)
    if value > peak {
      peak = value
      peakDate = p.date
      recovery = max(recovery, rec)
      bottomDate = p.date
      bottom = value
    } else {
      guard peak > 0 else {
        return empty("Drawdown ist bei nicht positivem Renditeindex nicht definiert.")
      }
      let loss = (peak - value) / peak
      if loss > maxDD {
        maxDD = loss
        maxStart = peakDate
        maxEnd = p.date
      }
      if value < bottom {
        bottom = value
        bottomDate = p.date
      }
    }
    longest = max(longest, dd)
    if i == timeline.count - 1 { recovery = max(recovery, rec) }
  }
  var returns: [Double] = []
  if timeline.count > 1 {
    for i in 1..<timeline.count {
      let p = timeline[i]
      let prev = timeline[i - 1]
      if p.value == 0 || prev.value == 0
        || ((try? isMarketHoliday(p.date, calendar: calendar)) ?? true)
      {
        continue
      }
      let a = 1 + prev.returnPercent! / 100
      let b = 1 + p.returnPercent! / 100
      guard a > 0 && b > 0 else { return empty("Volatilität benötigt positive Renditeindizes.") }
      returns.append(log(b / a))
    }
  }
  let n = returns.count
  let mean = returns.reduce(0, +) / Double(max(n, 1))
  var squared = 0.0
  var semi = 0.0
  for x in returns {
    let y = pow(x - mean, 2)
    squared += y
    if x < mean { semi += y }
  }
  let annual = n > 1 ? sqrt(squared / Double(n - 1) * 252) * 100 : 0
  let period = n > 1 ? sqrt(squared / Double(n - 1) * Double(n)) * 100 : 0
  let down = n > 1 ? sqrt(semi / Double(n - 1) * Double(n)) * 100 : 0
  return RiskMetrics(
    annualizedVolatilityPercent: annual, periodVolatilityPercent: period,
    downsideDeviationPercent: down, maxDrawdownPercent: maxDD * 100, maxDrawdownStart: maxStart,
    maxDrawdownEnd: maxEnd, longestDrawdownDays: longest, longestRecoveryDays: recovery,
    observations: n, warnings: [])
}
