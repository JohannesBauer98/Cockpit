import Foundation

public enum PortfolioCalculationError: Error, LocalizedError, Equatable, Sendable {
  case invalidDecimal(String)
  case invalidDate(String)
  case unsupported(String)
  public var errorDescription: String? {
    switch self {
    case .invalidDecimal(let x): return "Ungültiger Dezimalwert: \(x)"
    case .invalidDate(let x): return "Ungültiges Datum: \(x)"
    case .unsupported(let x): return x
    }
  }
}
func decimal(_ text: String) throws -> Decimal {
  guard
    text.range(of: #"^-?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$"#, options: .regularExpression)
      != nil, let v = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), !v.isNaN
  else { throw PortfolioCalculationError.invalidDecimal(text) }
  return v
}
func decimalString(_ value: Decimal) -> String { NSDecimalNumber(decimal: value).stringValue }
func rounded(_ value: Decimal, scale: Int16 = 2, mode: Decimal.RoundingMode = .plain) -> Decimal {
  var source = value
  var result = Decimal()
  NSDecimalRound(&result, &source, Int(scale), mode)
  return result
}
// PP uses HALF_DOWN for converted money and reciprocal exchange rates.
func halfDown(_ value: Decimal, scale: Int16) -> Decimal {
  let power = NSDecimalNumber(mantissa: 1, exponent: scale, isNegative: false).decimalValue
  let scaled = value * power
  let sign: Decimal = scaled < 0 ? -1 : 1
  let absolute = scaled * sign
  var input = absolute
  var floorValue = Decimal()
  NSDecimalRound(&floorValue, &input, 0, .down)
  let fraction = absolute - floorValue
  let roundedValue = fraction > Decimal(string: "0.5")! ? floorValue + 1 : floorValue
  return roundedValue * sign / power
}
func asDouble(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }
func localDay(_ date: String) -> String { String(date.prefix(10)) }
func utcCalendar() -> Calendar {
  var c = Calendar(identifier: .gregorian)
  c.timeZone = TimeZone(secondsFromGMT: 0)!
  return c
}
func parseDay(_ text: String) -> Date? {
  guard text.utf8.count == 10 else { return nil }
  let parts = text.split(separator: "-", omittingEmptySubsequences: false)
  guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
    let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2])
  else { return nil }
  let cal = utcCalendar()
  guard let value = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
  let c = cal.dateComponents([.year, .month, .day], from: value)
  return c.year == y && c.month == m && c.day == d ? value : nil
}
func dayString(_ date: Date) -> String {
  let c = utcCalendar().dateComponents([.year, .month, .day], from: date)
  return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}
func validDay(_ day: String) -> Bool { parseDay(day) != nil }
func validateIdentifiers(_ doc: PortfolioDocument) throws {
  for (label, ids) in [
    ("Wertpapier", doc.securities.map(\.id)), ("Konto", doc.accounts.map(\.id)),
    ("Depot", doc.portfolios.map(\.id)), ("Buchung", doc.transactions.map(\.id)),
  ] {
    if ids.contains(where: { $0.isEmpty }) || Set(ids).count != ids.count {
      throw PortfolioCalculationError.unsupported("Doppelte oder fehlende \(label)-ID.")
    }
  }
}
struct RateBook: Sendable {
  private var pairs: [String: [(String, Decimal)]] = [:]
  private var bases: Set<String> = []
  init(_ rates: [ExchangeRate]) throws {
    for r in rates {
      let n = try decimal(r.rate)
      guard n > 0 else { continue }
      pairs[r.baseCurrency + "|" + r.currency, default: []].append((r.date, n))
      bases.insert(r.baseCurrency)
    }
    for key in Array(pairs.keys) { pairs[key]?.sort { $0.0 < $1.0 } }
  }
  private func datedLookup(_ base: String, _ quote: String, _ date: String) -> (String, Decimal)? {
    if base == quote { return (date, 1) }
    guard let rows = pairs[base + "|" + quote] else { return nil }
    var lo = 0
    var hi = rows.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if rows[mid].0 <= date { lo = mid + 1 } else { hi = mid }
    }
    return lo > 0 ? rows[lo - 1] : nil
  }
  private func lookup(_ base: String, _ quote: String, _ date: String) -> Decimal? {
    datedLookup(base, quote, date)?.1
  }
  /// Date of the oldest leg of the same conversion path used by `rate`.
  func rateDate(_ from: String, _ to: String, _ date: String) -> String? {
    if from == to { return date }
    if let direct = datedLookup(from, to, date) { return direct.0 }
    if let inverse = datedLookup(to, from, date) { return inverse.0 }
    for base in bases.sorted() {
      if let a = datedLookup(base, from, date), let b = datedLookup(base, to, date) {
        return min(a.0, b.0)
      }
    }
    return nil
  }
  func rate(_ from: String, _ to: String, _ date: String) -> Decimal? {
    if from == to { return 1 }
    if let r = lookup(from, to, date) { return r }
    if let r = lookup(to, from, date) { return halfDown(1 / r, scale: 10) }
    for base in bases.sorted() {
      if let a = lookup(base, from, date), let b = lookup(base, to, date) {
        // PP chains an inverse series (rounded to ten places) with the direct series.
        return halfDown(1 / a, scale: 10) * b
      }
    }
    return nil
  }
  func transactionRate(_ t: Transaction, _ securityCurrency: String, _ target: String) -> Decimal? {
    if t.currency != target && securityCurrency == target,
      let unit = t.units.first(where: {
        $0.type == "GROSS_VALUE" && $0.forexCurrency == target && $0.exchangeRate != nil
      }), let x = try? decimal(unit.exchangeRate!), x > 0
    {
      return halfDown(1 / x, scale: 10)
    }
    return rate(t.currency, target, localDay(t.date))
  }
}
func quote(_ security: Security, _ date: String, ordered: [Price]? = nil) -> Price? {
  let rows = ordered ?? security.prices.sorted { $0.date < $1.date }
  let last = rows.last
  if let latest = security.latest, last == nil || (latest.date <= date && latest.date >= last!.date)
  {
    return latest
  }
  guard !rows.isEmpty else { return nil }
  var lo = 0
  var hi = rows.count
  while lo < hi {
    let m = (lo + hi) / 2
    if rows[m].date <= date { lo = m + 1 } else { hi = m }
  }
  return rows[max(lo - 1, 0)]
}
/// PP falls back to the last security transaction's gross unit price when no quote is available.
func valuationQuote(
  _ security: Security, _ date: String, last: Transaction?, rates: RateBook, ordered: [Price]? = nil
) throws -> (Price?, Bool) {
  if let p = quote(security, date, ordered: ordered) {
    guard validDay(p.date) else { throw PortfolioCalculationError.invalidDate(p.date) }
    if try decimal(p.value) != 0 { return (p, false) }
  }
  guard let t = last else { return (nil, false) }
  let shares = try decimal(t.shares)
  if shares == 0 { return (Price(date: localDay(t.date), value: "0"), true) }
  var charges: Decimal = 0
  for u in t.units where u.type == "FEE" || u.type == "TAX" {
    guard u.currency == t.currency else { return (nil, true) }
    charges += try decimal(u.amount)
  }
  let amount = try decimal(t.amount)
  let purchase = ["BUY", "DELIVERY_INBOUND", "TRANSFER_IN"].contains(t.type)
  var gross = purchase ? amount - charges : amount + charges
  if t.currency != security.currency && gross != 0 {
    if let unit = t.units.first(where: {
      $0.type == "GROSS_VALUE" && $0.forexCurrency == security.currency
    }), let fx = unit.forexAmount {
      gross = try decimal(fx)
    } else {
      guard let rate = rates.rate(t.currency, security.currency, localDay(t.date)) else {
        return (nil, true)
      }
      gross = halfDown(gross * rate, scale: 2)
    }
  }
  return (
    Price(
      date: localDay(t.date),
      value: decimalString(rounded(gross / shares, scale: 8, mode: .bankers))), true
  )
}
/// Comparable LocalDateTime key; textual precision does not change the instant.
func transactionTimeKey(_ value: String) -> String {
  let day = localDay(value)
  guard value.count > 10 else { return day + "T00:00:00.000000000" }
  let suffix = String(value.dropFirst(10))
  guard suffix.hasPrefix("T") else { return value }
  let components = suffix.dropFirst().split(separator: ":", omittingEmptySubsequences: false)
  guard components.count == 2 || components.count == 3 else { return value }
  let seconds = components.count == 3 ? String(components[2]) : "00"
  let fields = seconds.split(separator: ".", omittingEmptySubsequences: false)
  guard fields.count <= 2, fields[0].count == 2 else { return value }
  let fraction = fields.count == 2 ? String(fields[1]) : ""
  guard fraction.count <= 9, fraction.allSatisfy(\.isNumber) else { return value }
  return day + "T" + components[0] + ":" + components[1] + ":" + fields[0] + "." + fraction
    + String(repeating: "0", count: 9 - fraction.count)
}
func isLaterTransaction(_ candidate: Transaction, _ previous: Transaction) throws -> Bool {
  let candidateKey = transactionTimeKey(candidate.date)
  let previousKey = transactionTimeKey(previous.date)
  if candidateKey != previousKey { return candidateKey > previousKey }
  return try decimal(candidate.amount) > decimal(previous.amount)
}
/// Latest available rate on or before the date; one unit of `from` equals the returned units of `to`.
public func exchangeRate(_ document: PortfolioDocument, from: String, to: String, date: String)
  throws -> String?
{
  guard validDay(date) else { throw PortfolioCalculationError.invalidDate(date) }
  return try RateBook(document.exchangeRates ?? []).rate(from, to, date).map(decimalString)
}

/// Indexed historical FX lookup, reusable across a report instead of rebuilding the rate index.
public struct PortfolioFX: Sendable {
  private let book: RateBook
  public init(_ document: PortfolioDocument) throws {
    book = try RateBook(document.exchangeRates ?? [])
  }
  init(book: RateBook) { self.book = book }
  public func rate(from: String, to: String, date: String) throws -> String? {
    guard validDay(date) else { throw PortfolioCalculationError.invalidDate(date) }
    return book.rate(from, to, date).map(decimalString)
  }
  /// Convert a decimal monetary amount using the PP cent-rounding rule.
  public func convert(_ amount: String, from: String, to: String, date: String) throws -> String? {
    guard validDay(date) else { throw PortfolioCalculationError.invalidDate(date) }
    let value = try decimal(amount)
    if value == 0 { return "0" }
    return book.rate(from, to, date).map { decimalString(halfDown(value * $0, scale: 2)) }
  }
}
