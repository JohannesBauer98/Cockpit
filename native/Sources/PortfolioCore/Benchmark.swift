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
  try calculateBenchmark(
    doc, securityId: securityId,
    options: OverviewOptions(date: date, from: from, currency: currency))
}

/// Benchmark aligned to the first nonzero valuation of the requested client scope.
public func calculateBenchmark(
  _ doc: PortfolioDocument, securityId: String, options: OverviewOptions
) throws -> BenchmarkResult {
  try validateIdentifiers(doc)
  guard let from = options.from else {
    throw PortfolioCalculationError.unsupported("Für den Benchmark ist ein Beginn erforderlich.")
  }
  let date = options.date
  let target = options.currency ?? doc.baseCurrency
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
  guard !sorted.isEmpty else {
    return empty("Für den Benchmark fehlen historische Kurse.")
  }
  let availablePrices = try securityPricesIncludingLatest(security)
  guard let first = availablePrices.first, let last = availablePrices.last else {
    return empty("Für den Benchmark fehlen historische Kurse.")
  }
  let rates = try RateBook(doc.exchangeRates ?? [])
  let portfolio = try calculatePerformance(doc, options: options, rates: rates)
  if portfolio.timeline.isEmpty
    && scopedTransactions(doc, options).0.contains(where: { localDay($0.date) <= date })
  {
    return empty(
      "Der Benchmark kann ohne vollständige Bewertung der Datenreihe nicht ausgerichtet werden.")
  }
  let actualEnd = portfolio.timeline.last?.date ?? min(date, localToday())
  let firstValueDate = portfolio.timeline.first(where: { $0.value != 0 })?.date ?? actualEnd
  let benchmarkStart: String
  if firstValueDate > from {
    benchmarkStart = dayString(
      utcCalendar().date(byAdding: .day, value: -1, to: parseDay(firstValueDate)!)!)
  } else {
    benchmarkStart = firstValueDate
  }
  let start = max(benchmarkStart, first.date)
  let end = min(actualEnd, max(last.date, security.latest?.date ?? ""))
  guard start <= end else { return empty("Im Berichtszeitraum liegen keine Benchmark-Kurse vor.") }
  let adjustment: Double
  if portfolio.timeline.isEmpty {
    adjustment = 0
  } else if let startPoint = portfolio.timeline.first(where: { $0.date == start }),
    let value = startPoint.returnPercent
  {
    adjustment = value
  } else {
    return empty("Die Benchmark-Ausrichtung benötigt eine vollständige Portfolio-Renditereihe.")
  }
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
        date: current, value: asDouble(value),
        returnPercent: adjustment + asDouble((value / base! - 1) * 100)))
    current = dayString(utcCalendar().date(byAdding: .day, value: 1, to: parseDay(current)!)!)
  }
  let change = timeline.last!.returnPercent
  let irrStart = max(from, first.date)
  var warnings: [String] = []
  let annual: Double?
  if irrStart < date, let firstPrice = quote(security, irrStart, ordered: sorted),
    let lastPrice = quote(security, date, ordered: sorted),
    let startRate = rates.rate(security.currency, target, irrStart),
    let endRate = rates.rate(security.currency, target, date)
  {
    let startValue = halfDown((try decimal(firstPrice.value)) * startRate, scale: 8)
    let endValue = halfDown((try decimal(lastPrice.value)) * endRate, scale: 8)
    annual = solveIRR([(irrStart, -asDouble(startValue)), (date, asDouble(endValue))]).map {
      $0 * 100
    }
  } else {
    annual = nil
    if irrStart < date {
      warnings.append("Benchmark-IRR ist wegen fehlendem Kurs oder Wechselkurs nicht verfügbar.")
    }
  }
  return BenchmarkResult(
    securityId: securityId, currency: target, startDate: start, endDate: end, changePercent: change,
    annualizedReturnPercent: annual, timeline: timeline, warnings: warnings)
}

/// Risk of a benchmark's daily cumulative return series, using the same PP calendar rules.
public func calculateBenchmarkRisk(_ benchmark: BenchmarkResult, calendar: String = "default")
  -> RiskMetrics
{
  let points = benchmark.timeline.map {
    TimelinePoint(date: $0.date, value: $0.value, invested: 0, returnPercent: $0.returnPercent)
  }
  var risk = calculateRisk(points, calendar: calendar)
  let initial = benchmark.timeline.first?.returnPercent ?? 0
  let unadjusted = points.map { point -> TimelinePoint in
    var copy = point
    copy.returnPercent = point.returnPercent.map { $0 - initial }
    return copy
  }
  let volatility = calculateRisk(unadjusted, calendar: calendar)
  risk.annualizedVolatilityPercent = volatility.annualizedVolatilityPercent
  risk.periodVolatilityPercent = volatility.periodVolatilityPercent
  risk.downsideDeviationPercent = volatility.downsideDeviationPercent
  risk.observations = volatility.observations
  risk.warnings = Array(Set(risk.warnings + volatility.warnings + benchmark.warnings)).sorted()
  return risk
}
