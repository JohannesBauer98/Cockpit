import Foundation

public struct QuoteQualityInterval: Codable, Sendable, Equatable {
  public var start: String
  public var end: String
}

public struct QuoteQuality: Codable, Sendable, Equatable {
  public var firstQuoteDate: String?
  public var lastQuoteDate: String?
  public var checkInterval: QuoteQualityInterval?
  public var actualCount: Int
  public var expectedCount: Int
  /// A ratio from zero to one, as returned by PP; multiply by 100 for percent.
  public var completeness: Double
  public var missingIntervals: [QuoteQualityInterval]
  public var unexpectedIntervals: [QuoteQualityInterval]
}

/// PP's historical quote quality: manual feeds stop at their final historical
/// quote; other feeds stop at the local current date. Latest quotes are separate
/// from history and do not count here. `asOf` is injectable for reproducibility.
public func calculateQuoteQuality(_ security: Security, asOf: String? = nil) throws -> QuoteQuality
{
  let endDate = asOf ?? localToday()
  guard validDay(endDate) else { throw PortfolioCalculationError.invalidDate(endDate) }
  let prices = security.prices.sorted { $0.date < $1.date }
  for price in prices where !validDay(price.date) {
    throw PortfolioCalculationError.invalidDate(price.date)
  }
  guard Set(prices.map(\.date)).count == prices.count else {
    throw PortfolioCalculationError.unsupported(
      "Kursqualität benötigt eindeutige historische Kursdaten.")
  }
  guard let first = prices.first, let last = prices.last else {
    return QuoteQuality(
      firstQuoteDate: nil, lastQuoteDate: nil, checkInterval: nil,
      actualCount: 0, expectedCount: 0, completeness: 0, missingIntervals: [],
      unexpectedIntervals: [])
  }
  let start = first.date
  let end = security.feed == "MANUAL" ? last.date : endDate
  guard parseDay(end)!.timeIntervalSince(parseDay(start)!) / 86400 <= 50000 else {
    throw PortfolioCalculationError.unsupported("Zeitraum der Kursqualität ist zu lang.")
  }
  let requestedCalendar = security.calendar?.isEmpty == false ? security.calendar! : "default"
  let calendar =
    (try? isMarketHoliday("2000-01-03", calendar: requestedCalendar)) == nil
    ? "default" : requestedCalendar
  func next(_ day: String) -> String {
    dayString(utcCalendar().date(byAdding: .day, value: 1, to: parseDay(day)!)!)
  }
  var date = start
  var index = 0
  var actual = 0
  var expected = 0
  var missing: [String] = []
  var unexpected: [String] = []
  while date <= end {
    let holiday = try isMarketHoliday(date, calendar: calendar)
    if index < prices.count && prices[index].date == date {
      actual += 1
      expected += 1
      index += 1
      if holiday { unexpected.append(date) }
    } else if !holiday {
      expected += 1
      missing.append(date)
    }
    if date == end { break }
    date = next(date)
  }
  func conflate(_ dates: [String], bridgeHolidays: Bool) throws -> [QuoteQualityInterval] {
    var intervals: [QuoteQualityInterval] = []
    for day in dates {
      if let previous = intervals.last {
        var bridge = next(previous.end)
        while bridge < day && bridgeHolidays {
          guard try isMarketHoliday(bridge, calendar: calendar) else { break }
          bridge = next(bridge)
        }
        if bridge == day {
          intervals[intervals.count - 1].end = day
          continue
        }
      }
      intervals.append(QuoteQualityInterval(start: day, end: day))
    }
    return intervals
  }
  return QuoteQuality(
    firstQuoteDate: start, lastQuoteDate: last.date,
    checkInterval: QuoteQualityInterval(start: start, end: end), actualCount: actual,
    expectedCount: expected, completeness: expected == 0 ? 0 : Double(actual) / Double(expected),
    missingIntervals: try conflate(missing, bridgeHolidays: true),
    unexpectedIntervals: try conflate(unexpected, bridgeHolidays: false))
}
