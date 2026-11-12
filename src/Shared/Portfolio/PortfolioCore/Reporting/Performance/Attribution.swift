import Foundation

public struct AttributionBucket: Codable, Sendable, Equatable {
  public var securityId: String?
  public var earningsGross: String
  public var fees: String
  public var taxes: String
  public var realizedGain: String?
  public var unrealizedGain: String?
}
public struct PerformanceAttribution: Codable, Sendable, Equatable {
  public var currency: String
  public var startValue: String?
  public var endValue: String?
  public var netExternalFlows: String?
  public var totalChange: String?
  public var earningsGross: String?
  public var fees: String?
  public var taxes: String?
  public var investmentAndCurrencyChange: String?
  public var realizedGain: String?
  public var unrealizedGain: String?
  public var currencyGain: String?
  public var bySecurity: [AttributionBucket]
  public var warnings: [String]
}
private struct Bucket {
  var earnings: Decimal = 0
  var fees: Decimal = 0
  var taxes: Decimal = 0
}
public func calculateAttribution(_ doc: PortfolioDocument, options: OverviewOptions) throws
  -> PerformanceAttribution
{
  try validateIdentifiers(doc)
  let currency = options.currency ?? doc.baseCurrency
  let rates = try RateBook(doc.exchangeRates ?? [])
  let perf = try calculatePerformance(doc, options: options, rates: rates)
  var warnings = perf.warnings
  var valid = true
  var buckets: [String: Bucket] = [:]
  guard let from = options.from else {
    throw PortfolioCalculationError.unsupported(
      "Für die Erfolgsrechnung ist ein Beginn erforderlich.")
  }
  func converted(_ amount: Decimal, _ code: String, _ date: String) -> Decimal {
    if amount == 0 { return 0 }
    guard let rate = rates.rate(code, currency, date) else {
      valid = false
      warnings.append("Wechselkurs \(code)/\(currency) am \(date) fehlt.")
      return 0
    }
    return halfDown(amount * rate, scale: 2)
  }
  let (txs, _, _) = scopedTransactions(doc, options)
  for t in txs {
    let date = localDay(t.date)
    if date <= from || date > options.date { continue }
    let key = t.securityId ?? ""
    var bucket = buckets[key] ?? Bucket()
    var fee: Decimal = 0
    var tax: Decimal = 0
    for u in t.units where u.type == "FEE" || u.type == "TAX" {
      if u.currency != t.currency {
        valid = false
        warnings.append(
          "Einheit in \(u.currency) kann bei Buchung \(t.id) nicht zugeordnet werden.")
        continue
      }
      if u.type == "FEE" { fee += try decimal(u.amount) } else { tax += try decimal(u.amount) }
    }
    if t.ownerType == "portfolio" {
      bucket.fees += converted(fee, t.currency, date)
      bucket.taxes += converted(tax, t.currency, date)
    } else if t.type == "DIVIDENDS" || t.type == "INTEREST" {
      bucket.earnings += converted((try decimal(t.amount)) + fee + tax, t.currency, date)
      bucket.fees += converted(fee, t.currency, date)
      bucket.taxes += converted(tax, t.currency, date)
    } else if t.type == "INTEREST_CHARGE" {
      bucket.earnings -= converted(try decimal(t.amount), t.currency, date)
    } else if t.type == "FEES" || t.type == "FEES_REFUND" {
      bucket.fees += converted(
        (try decimal(t.amount)) * (t.type == "FEES" ? 1 : -1), t.currency, date)
    } else if t.type == "TAXES" || t.type == "TAX_REFUND" {
      bucket.taxes += converted(
        (try decimal(t.amount)) * (t.type == "TAXES" ? 1 : -1), t.currency, date)
    }
    buckets[key] = bucket
  }
  let reportingTimeline = perf.reportTimeline ?? perf.timeline
  guard let first = reportingTimeline.first, let last = reportingTimeline.last else {
    return PerformanceAttribution(
      currency: currency, startValue: nil, endValue: nil, netExternalFlows: nil, totalChange: nil,
      earningsGross: nil, fees: nil, taxes: nil, investmentAndCurrencyChange: nil,
      realizedGain: nil, unrealizedGain: nil, currencyGain: nil, bySecurity: [],
      warnings: Array(Set(warnings + ["Die Wertentwicklung ist nicht vollständig."])).sorted())
  }
  for v in [first.value, last.value, first.invested, last.invested]
  where abs(v * 100) > 9_007_199_254_740_991 {
    valid = false
    warnings.append("Die Wertentwicklung ist zu groß für die Zeitreihe.")
  }
  let start = rounded(Decimal(first.value))
  let end = rounded(Decimal(last.value))
  let external = rounded(Decimal(last.invested)) - rounded(Decimal(first.invested))
  let change = end - start - external
  let earnings = buckets.values.reduce(Decimal(0)) { $0 + $1.earnings }
  let fees = buckets.values.reduce(Decimal(0)) { $0 + $1.fees }
  let taxes = buckets.values.reduce(Decimal(0)) { $0 + $1.taxes }
  var detail: AttributionDetail?
  if valid {
    do {
      let value = try calculateAttributionDetail(doc, options: options, rates: rates)
      let difference =
        (change - earnings + fees + taxes) - (value.realized + value.unrealized + value.currency)
      if difference > Decimal(string: "0.01")! || difference < Decimal(string: "-0.01")! {
        warnings.append(
          "Die Gewinnaufteilung lässt sich mit den Ausgangsdaten nicht vollständig abstimmen.")
        detail = value
      } else {
        detail = value
      }
    } catch {
      warnings.append("Die Gewinnaufteilung ist unvollständig: \(error.localizedDescription)")
    }
  }
  return PerformanceAttribution(
    currency: currency, startValue: valid ? decimalString(start) : nil,
    endValue: valid ? decimalString(end) : nil,
    netExternalFlows: valid ? decimalString(external) : nil,
    totalChange: valid ? decimalString(change) : nil,
    earningsGross: valid ? decimalString(earnings) : nil, fees: valid ? decimalString(fees) : nil,
    taxes: valid ? decimalString(taxes) : nil,
    investmentAndCurrencyChange: valid ? decimalString(change - earnings + fees + taxes) : nil,
    realizedGain: detail.map { decimalString($0.realized) },
    unrealizedGain: detail.map { decimalString($0.unrealized) },
    currencyGain: detail.map { decimalString($0.currency) },
    bySecurity: valid
      ? Set(buckets.keys).union(detail?.realizedBySecurity.keys ?? [String: Decimal]().keys).union(
        detail?.unrealizedBySecurity.keys ?? [String: Decimal]().keys
      ).sorted().map { k in
        let b = buckets[k] ?? Bucket()
        return AttributionBucket(
          securityId: k.isEmpty ? nil : k, earningsGross: decimalString(b.earnings),
          fees: decimalString(b.fees), taxes: decimalString(b.taxes),
          realizedGain: detail.map { decimalString($0.realizedBySecurity[k] ?? 0) },
          unrealizedGain: detail.map { decimalString($0.unrealizedBySecurity[k] ?? 0) })
      } : [], warnings: Array(Set(warnings)).sorted())
}
