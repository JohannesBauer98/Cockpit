import Foundation

public struct SecurityPerformance: Codable, Sendable, Equatable {
  public var securityId: String
  public var name: String
  public var currency: String
  public var shares: String
  public var openingValue: String?
  public var endValue: String?
  public var dividends: String?
  public var fees: String?
  public var taxes: String?
  public var irr: Double?
  public var twr: Double?
  public var risk: RiskMetrics
  public var timeline: [TimelinePoint]
  public var warnings: [String]
}
public func calculateSecurityPerformance(_ doc: PortfolioDocument, options: OverviewOptions) throws
  -> [SecurityPerformance]
{
  try validateIdentifiers(doc)
  guard let from = options.from else {
    throw PortfolioCalculationError.unsupported(
      "Für die Wertpapierauswertung ist ein Beginn erforderlich.")
  }
  guard validDay(options.date) else { throw PortfolioCalculationError.invalidDate(options.date) }
  guard validDay(from) else { throw PortfolioCalculationError.invalidDate(from) }
  // PP's account-only filter has no holdings: security-linked cash entries
  // become account flows and cannot create security performance records.
  if options.accountId != nil { return [] }
  let currency = options.currency ?? doc.baseCurrency
  let rates = try RateBook(doc.exchangeRates ?? [])
  let portfolioIds = Set(
    doc.portfolios.filter { options.portfolioId == nil || $0.id == options.portfolioId }.map(\.id))
  let accounts: Set<String> =
    if let id = options.portfolioId {
      Set(doc.portfolios.filter { $0.id == id }.compactMap(\.referenceAccountId))
    } else { Set(doc.accounts.map(\.id)) }
  let relevant = doc.transactions.filter { t in
    t.securityId != nil && localDay(t.date) <= options.date
      && (t.ownerType == "portfolio"
        ? portfolioIds.contains(t.ownerId) : accounts.contains(t.ownerId))
  }
  var results: [SecurityPerformance] = []
  for security in doc.securities {
    let transactions = relevant.filter { $0.securityId == security.id }
    if transactions.isEmpty { continue }
    var warnings: [String] = []
    var pseudo: [Transaction] = []
    var shares: Decimal = 0
    var dividends: Decimal = 0
    var fees: Decimal = 0
    var taxes: Decimal = 0
    var known = true
    func convert(_ amount: Decimal, _ from: String, _ day: String) -> Decimal {
      if amount == 0 { return 0 }
      guard let rate = rates.rate(from, currency, day) else {
        known = false
        warnings.append("Wechselkurs \(from)/\(currency) am \(day) fehlt.")
        return 0
      }
      return halfDown(amount * rate, scale: 2)
    }
    for t in transactions.sorted(by: { transactionTimeKey($0.date) < transactionTimeKey($1.date) })
    {
      let day = localDay(t.date)
      let inPeriod = day > from && day <= options.date
      var unitTax: Decimal = 0
      var unitFee: Decimal = 0
      for u in t.units where u.type == "TAX" || u.type == "FEE" {
        if u.currency != t.currency {
          known = false
          warnings.append("Einheit in \(u.currency) kann für \(t.id) nicht verwendet werden.")
          continue
        }
        if u.type == "TAX" {
          unitTax += try decimal(u.amount)
        } else {
          unitFee += try decimal(u.amount)
        }
      }
      if t.ownerType == "portfolio" {
        let q = try decimal(t.shares)
        if ["BUY", "DELIVERY_INBOUND", "TRANSFER_IN"].contains(t.type) {
          shares += q
        } else if ["SELL", "DELIVERY_OUTBOUND", "TRANSFER_OUT"].contains(t.type) {
          shares -= q
        }
        if inPeriod {
          fees += convert(unitFee, t.currency, day)
          taxes += convert(unitTax, t.currency, day)
        }
        var x = t
        if ["BUY", "DELIVERY_INBOUND"].contains(t.type) {
          x.type = "DELIVERY_INBOUND"
          x.amount = decimalString((try decimal(t.amount)) - unitTax)
          x.crossEntryId = nil
          x.units = x.units.filter { $0.type != "TAX" }
        } else if ["SELL", "DELIVERY_OUTBOUND"].contains(t.type) {
          x.type = "DELIVERY_OUTBOUND"
          x.amount = decimalString((try decimal(t.amount)) + unitTax)
          x.crossEntryId = nil
          x.units = x.units.filter { $0.type != "TAX" }
        }
        pseudo.append(x)
      } else if ["DIVIDENDS", "FEES", "FEES_REFUND", "TAXES", "TAX_REFUND"].contains(t.type) {
        if inPeriod {
          let value = try decimal(t.amount)
          if t.type == "DIVIDENDS" {
            dividends += convert(value, t.currency, day)
          } else if t.type == "FEES" {
            fees += convert(value, t.currency, day)
          } else if t.type == "FEES_REFUND" {
            fees -= convert(value, t.currency, day)
          } else if t.type == "TAXES" {
            taxes += convert(value, t.currency, day)
          } else if t.type == "TAX_REFUND" {
            taxes -= convert(value, t.currency, day)
          }
          fees += convert(unitFee, t.currency, day)
          taxes += convert(unitTax, t.currency, day)
        }
        if t.type == "DIVIDENDS" {
          let gross = decimalString((try decimal(t.amount)) + unitTax)
          var x = t
          x.amount = gross
          x.units = x.units.filter { $0.type != "TAX" }
          pseudo.append(x)
          x.id = t.id + ":distribution"
          x.type = "REMOVAL"
          x.securityId = nil
          x.units = []
          pseudo.append(x)
        } else if ["FEES", "FEES_REFUND"].contains(t.type) {
          pseudo.append(t)
          var x = t
          x.id = t.id + ":offset"
          x.type = t.type == "FEES" ? "DEPOSIT" : "REMOVAL"
          x.securityId = nil
          x.units = []
          pseudo.append(x)
        }
      }
    }
    var filtered = doc
    filtered.securities = [security]
    filtered.accounts = doc.accounts.filter { accounts.contains($0.id) }
    filtered.portfolios = doc.portfolios.filter { portfolioIds.contains($0.id) }
    filtered.transactions = pseudo
    let perf = try calculatePerformance(
      filtered, options: OverviewOptions(date: options.date, from: from, currency: currency),
      rates: rates)
    warnings.append(contentsOf: perf.warnings)
    if let id = options.portfolioId,
      let ref = doc.portfolios.first(where: { $0.id == id })?.referenceAccountId,
      doc.portfolios.filter({ $0.referenceAccountId == ref }).count > 1
    {
      warnings.append(
        "Erträge des gemeinsamen Verrechnungskontos sind keinem Depot eindeutig zuordenbar.")
    }
    let reportingTimeline = perf.reportTimeline ?? perf.timeline
    var flows: [(String, Double)] = []
    if let first = reportingTimeline.first, first.value != 0 { flows.append((from, -first.value)) }
    var irrKnown = known
    for t in transactions.sorted(by: { transactionTimeKey($0.date) < transactionTimeKey($1.date) })
    {
      let day = localDay(t.date)
      if day <= from || day > options.date { continue }
      if t.ownerType == "portfolio" {
        let amount = try decimal(t.amount)
        guard
          let rate: Decimal = amount == 0
            ? 1 : rates.transactionRate(t, security.currency, currency)
        else {
          irrKnown = false
          continue
        }
        let monetary = halfDown(amount * rate, scale: 2)
        var tax: Decimal = 0
        for unit in t.units where unit.type == "TAX" {
          guard let taxRate = rates.rate(unit.currency, currency, day) else {
            irrKnown = false
            continue
          }
          tax += halfDown((try decimal(unit.amount)) * taxRate, scale: 2)
        }
        if ["BUY", "DELIVERY_INBOUND", "TRANSFER_IN"].contains(t.type) {
          flows.append((day, asDouble(-monetary + tax)))
        } else if ["SELL", "DELIVERY_OUTBOUND", "TRANSFER_OUT"].contains(t.type) {
          flows.append((day, asDouble(monetary + tax)))
        }
      } else if t.type == "DIVIDENDS" || t.type == "FEES" || t.type == "FEES_REFUND" {
        guard let rate = rates.rate(t.currency, currency, day) else {
          irrKnown = false
          continue
        }
        let value = halfDown((try decimal(t.amount)) * rate, scale: 2)
        if t.type == "DIVIDENDS" {
          var tax: Decimal = 0
          for unit in t.units where unit.type == "TAX" {
            guard let taxRate = rates.rate(unit.currency, currency, day) else {
              irrKnown = false
              continue
            }
            tax += halfDown((try decimal(unit.amount)) * taxRate, scale: 2)
          }
          flows.append((day, asDouble(value + tax)))
        } else {
          flows.append((day, asDouble(t.type == "FEES" ? -value : value)))
        }
      }
    }
    if let last = reportingTimeline.last, last.value != 0 {
      flows.append((options.date, last.value))
    }
    let securityIRR = irrKnown ? solveIRR(flows).map { $0 * 100 } : nil
    if !irrKnown {
      warnings.append(
        "Der interne Zinsfuß kann wegen fehlender Wechselkurse nicht berechnet werden.")
    }
    results.append(
      SecurityPerformance(
        securityId: security.id, name: security.name, currency: currency,
        shares: decimalString(shares),
        openingValue: reportingTimeline.first.map { decimalString(rounded(Decimal($0.value))) },
        endValue: reportingTimeline.last.map { decimalString(rounded(Decimal($0.value))) },
        dividends: known ? decimalString(dividends) : nil, fees: known ? decimalString(fees) : nil,
        taxes: known ? decimalString(taxes) : nil, irr: securityIRR, twr: perf.twr,
        risk: calculateRisk(perf.timeline), timeline: perf.timeline,
        warnings: Array(Set(warnings)).sorted()))
  }
  return results
}
