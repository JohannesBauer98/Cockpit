import Foundation

struct PerformanceResult {
  var timeline: [TimelinePoint]
  var irr: Double?
  var twr: Double?
  var warnings: [String]
  /// Full reporting-period valuations when the observable timeline ends today.
  var reportTimeline: [TimelinePoint]? = nil
}
private struct AccountState {
  var currency: String
  var balance: Decimal = 0
}
private let credit: Set<String> = [
  "DEPOSIT", "SELL", "DIVIDENDS", "INTEREST", "TAX_REFUND", "FEES_REFUND", "TRANSFER_IN",
]
private let debit: Set<String> = [
  "REMOVAL", "BUY", "INTEREST_CHARGE", "TAXES", "FEES", "TRANSFER_OUT",
]
private func plusDay(_ date: String, _ n: Int = 1) -> String {
  dayString(utcCalendar().date(byAdding: .day, value: n, to: parseDay(date)!)!)
}
private func days(_ a: String, _ b: String) -> Double {
  parseDay(b)!.timeIntervalSince(parseDay(a)!) / 86400
}
/// PP 0.90.0 uses halving for a negative-return initial guess and a numerical
/// Newton goal seek for the final root. This also reproduces its root choice
/// when cash flows have more than one mathematically valid solution.
func solveIRR(_ flows: [(String, Double)]) -> Double? {
  guard let first = flows.first else { return nil }
  let terms = flows.map { (days(first.0, $0.0) / 365, $0.1) }
  func npv(_ factor: Double) -> Double {
    terms.reduce(0) { $0 + $1.1 / pow(factor, $1.0) }
  }
  func sign(_ value: Double) -> Int { value > 0 ? 1 : value < 0 ? -1 : 0 }
  var sum = 0.0
  var compensation = 0.0
  for (_, value) in flows {
    let adjusted = value - compensation
    let next = sum + adjusted
    compensation = (next - sum) - adjusted
    sum = next
  }
  let fRight = sum - compensation
  let fLeft = flows.last!.1
  var guess: Double
  if sign(fLeft) == sign(fRight) {
    guess = 1.05
  } else {
    var left = 0.0
    var right = 1.0
    var rightValue = fRight
    while true {
      let center = (left + right) / 2
      if right - left < 0.001 {
        guess = center
        break
      }
      let value = npv(center)
      if value == 0 {
        guess = center
        break
      }
      if sign(value) == sign(rightValue) {
        right = center
        rightValue = value
      } else {
        left = center
      }
    }
  }
  var delta = 1.0
  for _ in 0..<500 {
    if !(delta > 0.00001) { break }
    let step = abs(guess) / 1_000_000
    let derivative = (npv(guess + step) - npv(guess - step)) / (2 * step)
    let next = guess - npv(guess) / derivative
    delta = abs(next - guess)
    guess = next
  }
  let result = guess - 1
  return result.isFinite ? result : nil
}

public struct IRRCashFlow: Sendable, Equatable {
  public var date: String
  public var amount: String
  public init(date: String, amount: String) {
    self.date = date
    self.amount = amount
  }
}
/// Internal rate of return in percentage points; undefined PP results return nil.
public func calculateIRR(_ cashFlows: [IRRCashFlow]) throws -> Double? {
  var flows: [(String, Double)] = []
  for flow in cashFlows {
    guard validDay(flow.date) else { throw PortfolioCalculationError.invalidDate(flow.date) }
    flows.append((flow.date, asDouble(try decimal(flow.amount))))
  }
  return solveIRR(flows).map { $0 * 100 }
}

func scopedTransactions(_ doc: PortfolioDocument, _ options: OverviewOptions) -> (
  [Transaction], Set<String>, Set<String>
) {
  let includedAccounts = Set(
    doc.accounts.filter { a in
      (options.accountId == nil || a.id == options.accountId)
        && (options.portfolioId == nil
          || (options.includeReferenceAccount
            && doc.portfolios.contains { p in
              p.id == options.portfolioId && p.referenceAccountId == a.id
            }))
    }.map(\.id))
  let portfolios = Set(
    doc.portfolios.filter { p in
      options.accountId == nil && (options.portfolioId == nil || p.id == options.portfolioId)
    }.map(\.id))
  let used = Set(
    doc.transactions.filter { $0.ownerType == "portfolio" && portfolios.contains($0.ownerId) }
      .compactMap(\.securityId))
  var groups: [String: [Transaction]] = [:]
  for t in doc.transactions { if let id = t.crossEntryId { groups[id, default: []].append(t) } }
  func selected(_ t: Transaction) -> Bool {
    t.ownerType == "account" ? includedAccounts.contains(t.ownerId) : portfolios.contains(t.ownerId)
  }
  var txs = doc.transactions.filter(selected).map { t -> Transaction in
    guard options.portfolioId != nil || options.accountId != nil else { return t }
    var x = t
    let peer = t.crossEntryId.flatMap { groups[$0]?.first(where: { $0.id != t.id }) }
    let inside = peer.map(selected) ?? false
    if t.ownerType == "portfolio" && !inside {
      if ["BUY", "TRANSFER_IN"].contains(t.type) {
        x.type = "DELIVERY_INBOUND"
      } else if ["SELL", "TRANSFER_OUT"].contains(t.type) {
        x.type = "DELIVERY_OUTBOUND"
      }
    }
    if t.ownerType == "account" {
      if !inside && ["BUY", "TRANSFER_OUT"].contains(t.type) {
        x.type = "REMOVAL"
      } else if !inside && ["SELL", "TRANSFER_IN"].contains(t.type) {
        x.type = "DEPOSIT"
      } else if let id = t.securityId, !used.contains(id) {
        if ["DIVIDENDS", "TAX_REFUND", "FEES_REFUND"].contains(t.type) {
          x.type = "DEPOSIT"
        } else if ["TAXES", "FEES"].contains(t.type) {
          x.type = "REMOVAL"
        }
      }
      if x.type != t.type {
        x.securityId = nil
        x.units = []
      }
    }
    return x
  }
  var accounts = includedAccounts
  if let portfolioId = options.portfolioId, !options.includeReferenceAccount,
    let reference = doc.portfolios.first(where: { $0.id == portfolioId })?.referenceAccountId,
    doc.accounts.contains(where: { $0.id == reference })
  {
    accounts.insert(reference)
    for t in doc.transactions
    where t.ownerType == "account" && t.ownerId == reference
      && t.securityId.map({ used.contains($0) }) == true
    {
      let withdrawal = ["DIVIDENDS", "TAX_REFUND", "FEES_REFUND"].contains(t.type)
      let deposit = ["TAXES", "FEES"].contains(t.type)
      if !withdrawal && !deposit { continue }
      txs.append(t)
      var offset = t
      offset.id = t.id + ":scope-offset"
      offset.type = withdrawal ? "REMOVAL" : "DEPOSIT"
      offset.securityId = nil
      offset.units = []
      offset.crossEntryId = nil
      txs.append(offset)
    }
  }
  return (txs, accounts, portfolios)
}
func localToday() -> String {
  var localCalendar = Calendar(identifier: .gregorian)
  localCalendar.timeZone = .current
  let components = localCalendar.dateComponents([.year, .month, .day], from: Date())
  return String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
}

func calculatePerformance(_ doc: PortfolioDocument, options: OverviewOptions, rates: RateBook)
  throws -> PerformanceResult
{
  let today = localToday()
  guard options.date > today, validDay(options.date) else {
    return try calculateReportingPerformance(doc, options: options, rates: rates)
  }
  // PP clips the actual TWR/risk timeline at local today, but computes its
  // performance snapshot and IRR for the full requested reporting period.
  let report = try calculateReportingPerformance(doc, options: options, rates: rates)
  var actualOptions = options
  actualOptions.date = today
  if let start = actualOptions.from, start > today { actualOptions.from = today }
  var actual = try calculateReportingPerformance(doc, options: actualOptions, rates: rates)
  if actual.timeline.isEmpty, report.timeline.isEmpty == false {
    let first = actualOptions.from ?? today
    guard validDay(first), days(first, today) <= 50000 else { return actual }
    var date = first
    while date <= today {
      try Task.checkCancellation()
      actual.timeline.append(TimelinePoint(date: date, value: 0, invested: 0, returnPercent: 0))
      date = plusDay(date)
    }
    actual.twr = 0
  }
  actual.irr = report.irr
  actual.reportTimeline = report.timeline
  actual.warnings = Array(Set(actual.warnings + report.warnings)).sorted()
  return actual
}

func calculateReportingPerformance(_ doc: PortfolioDocument, options: OverviewOptions, rates: RateBook)
  throws -> PerformanceResult
{
  guard validDay(options.date) else { throw PortfolioCalculationError.invalidDate(options.date) }
  if let from = options.from, !validDay(from) { throw PortfolioCalculationError.invalidDate(from) }
  for t in doc.transactions where !validDay(localDay(t.date)) {
    throw PortfolioCalculationError.invalidDate(t.date)
  }
  let (scoped, accountIds, _) = scopedTransactions(doc, options)
  let txs = scoped.filter { localDay($0.date) <= options.date }.sorted {
    transactionTimeKey($0.date) < transactionTimeKey($1.date)
  }
  guard let first = txs.first else {
    return PerformanceResult(
      timeline: [], irr: nil, twr: nil,
      warnings: ["Für die Renditeberechnung liegen keine Buchungen vor."])
  }
  let start = options.from ?? plusDay(localDay(first.date), -1)
  guard start <= options.date else {
    return PerformanceResult(
      timeline: [], irr: nil, twr: nil,
      warnings: ["Der Beginn des Berichtszeitraums liegt nach dem Ende."])
  }
  guard days(start, options.date) <= 50000 else {
    return PerformanceResult(
      timeline: [], irr: nil, twr: nil,
      warnings: ["Der Berichtszeitraum ist für die Tagesberechnung zu lang."])
  }
  let currency = options.currency ?? doc.baseCurrency
  let securities = Dictionary(uniqueKeysWithValues: doc.securities.map { ($0.id, $0) })
  let priceIndex = Dictionary(
    uniqueKeysWithValues: doc.securities.map {
      ($0.id, $0.prices.sorted { $0.date < $1.date })
    })
  var accounts = Dictionary(
    uniqueKeysWithValues: doc.accounts.filter { accountIds.contains($0.id) }.map {
      ($0.id, AccountState(currency: $0.currency))
    })
  var positions: [String: Decimal] = [:]
  var lastBySecurity: [String: Transaction] = [:]
  var warnings: [String] = []
  var failed = false
  var index = 0
  func apply(_ t: Transaction) throws {
    if t.ownerType == "account" {
      guard var a = accounts[t.ownerId], a.currency == t.currency else {
        failed = true
        return
      }
      let v = try decimal(t.amount)
      if credit.contains(t.type) {
        a.balance += v
      } else if debit.contains(t.type) {
        a.balance -= v
      } else {
        failed = true
      }
      accounts[t.ownerId] = a
    } else {
      guard let sid = t.securityId else {
        failed = true
        return
      }
      let key = t.ownerId + "|" + sid
      let q = try decimal(t.shares)
      if let old = lastBySecurity[sid] {
        if try isLaterTransaction(t, old) { lastBySecurity[sid] = t }
      } else {
        lastBySecurity[sid] = t
      }
      if ["BUY", "DELIVERY_INBOUND", "TRANSFER_IN"].contains(t.type) {
        positions[key, default: 0] += q
      } else if ["SELL", "DELIVERY_OUTBOUND", "TRANSFER_OUT"].contains(t.type) {
        positions[key, default: 0] -= q
      } else {
        failed = true
      }
    }
  }
  func converted(_ amount: Decimal, _ from: String, _ date: String) -> Decimal? {
    if amount == 0 { return 0 }
    guard let rate = rates.rate(from, currency, date) else { return nil }
    return halfDown(amount * rate, scale: 2)
  }
  func valueAt(_ date: String) throws -> Decimal? {
    var total: Decimal = 0
    for a in accounts.values {
      guard let v = converted(a.balance, a.currency, date) else { return nil }
      total += v
    }
    var joint: [String: Decimal] = [:]
    for (key, q) in positions {
      guard let index = key.firstIndex(of: "|") else { return nil }
      let sid = String(key[key.index(after: index)...])
      joint[sid, default: 0] += q
    }
    for (sid, q) in joint {
      if q == 0 { continue }
      guard let security = securities[sid] else { return nil }
      let (found, derived) = try valuationQuote(
        security, date, last: lastBySecurity[sid], rates: rates, ordered: priceIndex[sid])
      guard let p = found else { return nil }
      if derived && !warnings.contains("Ein Kurs wurde aus der letzten Buchung abgeleitet.") {
        warnings.append("Ein Kurs wurde aus der letzten Buchung abgeleitet.")
      }
      if p.date > date
        && !warnings.contains("Die Bewertung enthält einen Kurs nach dem Bewertungsdatum.")
      {
        warnings.append("Die Bewertung enthält einen Kurs nach dem Bewertungsdatum.")
      }
      let value = rounded(q * (try decimal(p.value)))
      guard let v = converted(value, security.currency, date) else { return nil }
      total += v
    }
    return total
  }
  while index < txs.count && localDay(txs[index].date) <= start {
    try apply(txs[index])
    index += 1
  }
  guard var previous = try valueAt(start), !failed else {
    return PerformanceResult(
      timeline: [], irr: nil, twr: nil,
      warnings: ["Bewertung zu Beginn des Berichtszeitraums ist unvollständig."])
  }
  var absolute: Decimal? = 0
  for t in txs where localDay(t.date) <= start {
    let inbound = t.ownerType == "account" ? t.type == "DEPOSIT" : t.type == "DELIVERY_INBOUND"
    let outbound = t.ownerType == "account" ? t.type == "REMOVAL" : t.type == "DELIVERY_OUTBOUND"
    if inbound || outbound {
      let amount = try decimal(t.amount)
      if let value = converted(amount, t.currency, localDay(t.date)), let current = absolute {
        absolute = current + (inbound ? value : -value)
      } else {
        absolute = nil
      }
    }
  }
  if absolute == nil {
    warnings.append(
      "Absolut eingezahltes Kapital ist wegen fehlender historischer Wechselkurse unvollständig.")
  }
  var invested = previous
  var factor = 1.0
  var twrKnown = true
  var timeline = [
    TimelinePoint(
      date: start, value: asDouble(previous), invested: asDouble(previous), returnPercent: 0,
      absoluteInvested: absolute.map(asDouble), inbound: 0, outbound: 0, earningsGross: 0,
      earningsNet: 0, dividendsGross: 0, dividendsNet: 0, interestGross: 0, interestNet: 0,
      interestCreditsGross: 0, interestCreditsNet: 0, interestCharges: 0, fees: 0, taxes: 0,
      buys: 0, sells: 0)
  ]
  var flows: [(String, Double)] = []
  if previous != 0 { flows.append((start, -asDouble(previous))) }
  var date = plusDay(start)
  while date <= options.date {
    try Task.checkCancellation()
    var inbound: Decimal = 0
    var outbound: Decimal = 0
    var gross: Decimal = 0
    var net: Decimal = 0
    var divGross: Decimal = 0
    var divNet: Decimal = 0
    var intGross: Decimal = 0
    var intNet: Decimal = 0
    var intCreditsGross: Decimal = 0
    var intCreditsNet: Decimal = 0
    var intCharges: Decimal = 0
    var fees: Decimal = 0
    var taxes: Decimal = 0
    var buys: Decimal = 0
    var sells: Decimal = 0
    var detailsKnown = true
    while index < txs.count && localDay(txs[index].date) == date {
      let t = txs[index]
      index += 1
      try apply(t)
      let amount = try decimal(t.amount)
      let unitFee = try t.units.filter { $0.type == "FEE" }.reduce(Decimal(0)) { sum, u in
        guard u.currency == t.currency else {
          detailsKnown = false
          return sum
        }
        return sum + (try decimal(u.amount))
      }
      let unitTax = try t.units.filter { $0.type == "TAX" }.reduce(Decimal(0)) { sum, u in
        guard u.currency == t.currency else {
          detailsKnown = false
          return sum
        }
        return sum + (try decimal(u.amount))
      }
      func detail(_ value: Decimal) -> Decimal {
        guard let x = converted(value, t.currency, date) else {
          detailsKnown = false
          return 0
        }
        return x
      }
      if t.ownerType == "portfolio" {
        fees += detail(unitFee)
        taxes += detail(unitTax)
        if t.type == "BUY" {
          buys += detail(amount)
        } else if t.type == "SELL" {
          sells += detail(amount)
        }
      } else if ["DIVIDENDS", "INTEREST"].contains(t.type) {
        let g = detail(amount + unitFee + unitTax)
        let n = detail(amount)
        gross += g
        net += n
        if t.type == "DIVIDENDS" {
          divGross += g
          divNet += n
        } else {
          intGross += g
          intNet += n
          intCreditsGross += g
          intCreditsNet += n
        }
        // PP ClientIndex records fees on dividends, but not on interest credits.
        if t.type == "DIVIDENDS" { fees += detail(unitFee) }
        taxes += detail(unitTax)
      } else if t.type == "INTEREST_CHARGE" {
        let value = detail(amount)
        gross -= value
        net -= value
        intGross -= value
        intNet -= value
        intCharges += value
      } else if ["FEES", "FEES_REFUND"].contains(t.type) {
        fees += detail(amount) * (t.type == "FEES" ? 1 : -1)
      } else if ["TAXES", "TAX_REFUND"].contains(t.type) {
        taxes += detail(amount) * (t.type == "TAXES" ? 1 : -1)
      }
      let isIn = t.ownerType == "account" ? t.type == "DEPOSIT" : t.type == "DELIVERY_INBOUND"
      let isOut = t.ownerType == "account" ? t.type == "REMOVAL" : t.type == "DELIVERY_OUTBOUND"
      let irrIn =
        t.ownerType == "account"
        ? ["DEPOSIT", "TRANSFER_IN"].contains(t.type)
        : ["DELIVERY_INBOUND", "TRANSFER_IN"].contains(t.type)
      let irrOut =
        t.ownerType == "account"
        ? ["REMOVAL", "TRANSFER_OUT"].contains(t.type)
        : ["DELIVERY_OUTBOUND", "TRANSFER_OUT"].contains(t.type)
      if isIn || isOut || irrIn || irrOut {
        let amount = try decimal(t.amount)
        guard let value = converted(amount, t.currency, date) else {
          failed = true
          continue
        }
        if isIn { inbound += value }
        if isOut { outbound += value }
        if irrIn { flows.append((date, -asDouble(value))) }
        if irrOut { flows.append((date, asDouble(value))) }
      }
    }
    guard let current = try valueAt(date), !failed else {
      return PerformanceResult(
        timeline: [], irr: nil, twr: nil,
        warnings: [
          "Rendite und Zeitreihe können am \(date) wegen fehlender Kurse, Wechselkurse oder Buchungsdaten nicht berechnet werden."
        ])
    }
    let denominator = previous + inbound
    if denominator != 0 {
      factor *= asDouble((current + outbound) / denominator)
    } else if current - inbound + outbound - previous != 0 {
      warnings.append("Rendite am \(date) ohne Anfangskapital ist nicht bestimmbar.")
      twrKnown = false
    }
    invested += inbound - outbound
    if let old = absolute { absolute = old + inbound - outbound }
    if !detailsKnown
      && !warnings.contains("Tägliche Erträge, Gebühren oder Steuern sind unvollständig.")
    {
      warnings.append("Tägliche Erträge, Gebühren oder Steuern sind unvollständig.")
    }
    timeline.append(
      TimelinePoint(
        date: date, value: asDouble(current), invested: asDouble(invested),
        returnPercent: twrKnown ? (factor - 1) * 100 : nil,
        absoluteInvested: absolute.map(asDouble), inbound: asDouble(inbound),
        outbound: asDouble(outbound), earningsGross: detailsKnown ? asDouble(gross) : nil,
        earningsNet: detailsKnown ? asDouble(net) : nil,
        dividendsGross: detailsKnown ? asDouble(divGross) : nil,
        dividendsNet: detailsKnown ? asDouble(divNet) : nil,
        interestGross: detailsKnown ? asDouble(intGross) : nil,
        interestNet: detailsKnown ? asDouble(intNet) : nil,
        interestCreditsGross: detailsKnown ? asDouble(intCreditsGross) : nil,
        interestCreditsNet: detailsKnown ? asDouble(intCreditsNet) : nil,
        interestCharges: detailsKnown ? asDouble(intCharges) : nil,
        fees: detailsKnown ? asDouble(fees) : nil, taxes: detailsKnown ? asDouble(taxes) : nil,
        buys: detailsKnown ? asDouble(buys) : nil, sells: detailsKnown ? asDouble(sells) : nil))
    previous = current
    date = plusDay(date)
  }
  if previous != 0 { flows.append((options.date, asDouble(previous))) }
  let irr = solveIRR(flows).map { $0 * 100 }
  if irr == nil {
    warnings.append("Interner Zinsfuß ist für diese Zahlungsreihe nicht eindeutig bestimmbar.")
  }
  return PerformanceResult(
    timeline: timeline, irr: irr, twr: twrKnown ? (factor - 1) * 100 : nil, warnings: warnings)
}
