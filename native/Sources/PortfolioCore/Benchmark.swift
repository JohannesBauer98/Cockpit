import Foundation

public struct BenchmarkPoint: Codable, Sendable, Equatable {
  public var date: String
  public var value: Double
  public var returnPercent: Double
}
public struct BenchmarkResult: Codable, Sendable, Equatable {
  public var securityId: String
  public var currency: String
  public var startDate: String?
  public var endDate: String?
  public var changePercent: Double?
  public var annualizedReturnPercent: Double?
  public var timeline: [BenchmarkPoint]
  public var warnings: [String]
}
public func calculateBenchmark(
  _ doc: PortfolioDocument, securityId: String, from: String, date: String, currency: String? = nil
) throws -> BenchmarkResult {
  try validateIdentifiers(doc)
  let target = currency ?? doc.baseCurrency
  func empty(_ message: String) -> BenchmarkResult {
    BenchmarkResult(
      securityId: securityId, currency: target, startDate: nil, endDate: nil, changePercent: nil,
      annualizedReturnPercent: nil, timeline: [], warnings: [message])
  }
  guard validDay(from), validDay(date) else {
    throw PortfolioCalculationError.invalidDate(!validDay(from) ? from : date)
  }
  guard let security = doc.securities.first(where: { $0.id == securityId }) else {
    return empty("Benchmark-Wertpapier fehlt.")
  }
  guard from <= date else { return empty("Der Beginn des Berichtszeitraums liegt nach dem Ende.") }
  let sorted = security.prices.sorted { $0.date < $1.date }
  for p in sorted where !validDay(p.date) { throw PortfolioCalculationError.invalidDate(p.date) }
  if let latest = security.latest, !validDay(latest.date) {
    throw PortfolioCalculationError.invalidDate(latest.date)
  }
  guard let first = sorted.first, let last = sorted.last else {
    return empty("Für den Benchmark fehlen historische Kurse.")
  }
  let start = max(from, first.date)
  let end = min(date, max(last.date, security.latest?.date ?? ""))
  guard start <= end else { return empty("Im Berichtszeitraum liegen keine Benchmark-Kurse vor.") }
  let rates = try RateBook(doc.exchangeRates ?? [])
  var timeline: [BenchmarkPoint] = []
  var current = start
  var base: Decimal?
  while current <= end {
    guard timeline.count <= 50000 else { return empty("Der Benchmark-Zeitraum ist zu lang.") }
    guard let price = quote(security, current, ordered: sorted),
      let rate = rates.rate(security.currency, target, current)
    else { return empty("Benchmark-Kurs oder Wechselkurs am \(current) fehlt.") }
    let value = halfDown((try decimal(price.value)) * rate, scale: 8)
    guard value > 0 else { return empty("Benchmark benötigt positive Kurse.") }
    if base == nil { base = value }
    timeline.append(
      BenchmarkPoint(
        date: current, value: asDouble(value), returnPercent: asDouble((value / base! - 1) * 100)))
    current = dayString(utcCalendar().date(byAdding: .day, value: 1, to: parseDay(current)!)!)
  }
  let change = timeline.last!.returnPercent
  let days = parseDay(end)!.timeIntervalSince(parseDay(start)!) / 86400
  let annual: Double? = days > 0 ? (pow(1 + change / 100, 365 / days) - 1) * 100 : nil
  return BenchmarkResult(
    securityId: securityId, currency: target, startDate: start, endDate: end, changePercent: change,
    annualizedReturnPercent: annual, timeline: timeline, warnings: [])
}

/// Risk of a benchmark's daily cumulative return series, using the same PP calendar rules.
public func calculateBenchmarkRisk(_ benchmark: BenchmarkResult, calendar: String = "default")
  -> RiskMetrics
{
  let points = benchmark.timeline.map {
    TimelinePoint(date: $0.date, value: $0.value, invested: 0, returnPercent: $0.returnPercent)
  }
  var risk = calculateRisk(points, calendar: calendar)
  risk.warnings = Array(Set(risk.warnings + benchmark.warnings)).sorted()
  return risk
}
