import Foundation

public struct InterestRatePoint: Codable, Sendable, Equatable {
  public var date: String
  /// Annualized interest rate in percent, e.g. "1.5" for 1.5% p.a.
  public var rate: String
  public init(date: String, rate: String) {
    self.date = date
    self.rate = rate
  }
}

public enum InterestRateInterval: String, Codable, Sendable, CaseIterable {
  case daily = "DAILY"
  case monthly = "MONTHLY"
}
public enum InterestRateMaturity: String, Codable, Sendable, CaseIterable {
  case overnight = "OVER_NIGHT"
  case oneMonth = "ONE_MONTH"
  case twoMonths = "TWO_MONTHS"
  case threeMonths = "THREE_MONTHS"
  case sixMonths = "SIX_MONTHS"
  case oneYear = "ONE_YEAR"
  case twoYears = "TWO_YEARS"
  case threeYears = "THREE_YEARS"
  case fiveYears = "FIVE_YEARS"
  case sevenYears = "SEVEN_YEARS"
  case tenYears = "TEN_YEARS"
}

/// Portfolio Performance 0.90.0 ACT/360 converter. The original accepts both
/// interval values but applies the same day-count formula for each of them.
public func convertInterestRatesToPrices(
  _ input: [InterestRatePoint], interval: InterestRateInterval, maturity: InterestRateMaturity
) throws -> [Price] {
  try interestRateIndex(input, interval: interval, maturity: maturity).map {
    Price(date: $0.0, value: decimalString(rounded($0.1, scale: 8)))
  }
}

private func interestRateIndex(
  _ input: [InterestRatePoint], interval: InterestRateInterval, maturity: InterestRateMaturity
) throws -> [(String, Decimal)] {
  _ = interval
  var rows: [(Int, String, Decimal)] = []
  for (index, point) in input.enumerated() {
    guard validDay(point.date) else { throw PortfolioCalculationError.invalidDate(point.date) }
    let value = try decimal(point.rate)
    rows.append((index, point.date, value))
  }
  rows.sort { a, b in
    if a.1 == b.1 { return a.0 < b.0 }
    return a.1 < b.1
  }
  guard let first = rows.first else { return [] }
  func divide(_ numerator: Decimal, _ denominator: Decimal) throws -> Decimal {
    guard denominator != 0 else {
      throw PortfolioCalculationError.unsupported("Zinslaufzeit ergibt eine Division durch null.")
    }
    let value = rounded(numerator / denominator, scale: 20, mode: .bankers)
    guard !value.isNaN else {
      throw PortfolioCalculationError.unsupported("Zinslaufzeit ist nicht berechenbar.")
    }
    return value
  }
  func modifiedDuration(_ maturity: InterestRateMaturity, _ rate: Decimal) throws -> Decimal {
    let duration: Decimal
    let payments: Decimal
    switch maturity {
    case .overnight: return 0
    case .oneMonth:
      duration = try divide(1, 12)
      payments = 12
    case .twoMonths:
      duration = try divide(1, 6)
      payments = 6
    case .threeMonths:
      duration = Decimal(string: "0.25")!
      payments = 4
    case .sixMonths:
      duration = Decimal(string: "0.5")!
      payments = 2
    case .oneYear:
      duration = 1
      payments = 1
    default:
      let years: Int
      switch maturity {
      case .twoYears: years = 2
      case .threeYears: years = 3
      case .fiveYears: years = 5
      case .sevenYears: years = 7
      case .tenYears: years = 10
      default: throw PortfolioCalculationError.unsupported("Unbekannte Zinslaufzeit.")
      }
      var power: Decimal = 1
      var weighted: Decimal = 0
      var present: Decimal = 0
      for year in 1...years {
        power *= 1 + rate
        let payment = try divide(rate, power)
        present += payment
        weighted += payment * Decimal(year)
      }
      let principal = try divide(1, power)
      present += principal
      weighted += principal * Decimal(years)
      duration = try divide(weighted, present)
      payments = 1
    }
    return try divide(duration, 1 + divide(rate, payments))
  }
  var value: Decimal = 100
  var result: [(String, Decimal)] = [(first.1, 100)]
  for i in 0..<(rows.count - 1) {
    let previous = rows[i]
    let next = rows[i + 1]
    let days = Int(parseDay(next.1)!.timeIntervalSince(parseDay(previous.1)!) / 86400)
    let daily = try divide(previous.2, 36_000)
    value += Decimal(days) * value * daily
    if maturity != .overnight {
      let duration = try modifiedDuration(maturity, previous.2 / 100)
      value *= 1 + duration * (previous.2 - next.2) / 100
    }
    guard !value.isNaN else {
      throw PortfolioCalculationError.unsupported("Zinsreihe überschreitet den Dezimalbereich.")
    }
    result.append((next.1, value))
  }
  return result
}

/// EONIA adjusted by 8.5 basis points and aligned to the €STR index at the
/// first observation on or after 2019-10-01. Only earlier prices are returned.
/// `lastObservationDate` includes skipped nonnumeric observations, if any.
public func convertEONIAToEstrPrehistory(
  _ input: [InterestRatePoint], lastObservationDate: String? = nil
) throws -> [Price] {
  guard let latest = input.map(\.date).max() else {
    throw PortfolioCalculationError.unsupported("Für die EONIA-Verkettung fehlen Zinsdaten.")
  }
  let last = lastObservationDate ?? latest
  guard validDay(last), validDay(latest), last >= latest else {
    throw PortfolioCalculationError.invalidDate(last)
  }
  var next = dayString(utcCalendar().date(byAdding: .day, value: 1, to: parseDay(last)!)!)
  while try isMarketHoliday(next, calendar: "TARGET2") {
    next = dayString(utcCalendar().date(byAdding: .day, value: 1, to: parseDay(next)!)!)
  }
  var adjusted = try input.map { point in
    InterestRatePoint(
      date: point.date, rate: decimalString((try decimal(point.rate)) - Decimal(string: "0.085")!))
  }
  // The source app appends a zero rate, then applies the same 8.5-basis-point adjustment.
  adjusted.append(InterestRatePoint(date: next, rate: "-0.085"))
  let index = try interestRateIndex(adjusted, interval: .daily, maturity: .overnight)
  guard let anchor = index.first(where: { $0.0 >= "2019-10-01" })?.1, anchor != 0 else {
    throw PortfolioCalculationError.unsupported(
      "Ein EONIA-Anker am oder nach dem 01.10.2019 fehlt.")
  }
  let factor = rounded(100 / anchor, scale: 20, mode: .bankers)
  guard !factor.isNaN else {
    throw PortfolioCalculationError.unsupported("EONIA-Anpassung ist nicht berechenbar.")
  }
  return index.filter { $0.0 < "2019-10-01" }.map {
    Price(date: $0.0, value: decimalString(rounded($0.1 * factor, scale: 8)))
  }
}
