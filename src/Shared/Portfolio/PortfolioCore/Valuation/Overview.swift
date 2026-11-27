import Foundation

private struct Lot {
  var shares: Decimal
  var cost: Decimal?
  var targetCost: Decimal?
}
private struct Position {
  var portfolioId: String
  var securityId: String
  var shares: Decimal = 0
  var lots: [Lot] = []
  var warnings: [String] = []
  var hadShort = false
}
private struct Average {
  var shares: Decimal = 0
  var cost: Decimal? = 0
  var targetCost: Decimal? = 0
}
private let incoming: Set<String> = [
  "DEPOSIT", "SELL", "DIVIDENDS", "INTEREST", "TAX_REFUND", "FEES_REFUND", "TRANSFER_IN",
]
private let outgoing: Set<String> = [
  "REMOVAL", "BUY", "INTEREST_CHARGE", "TAXES", "FEES", "TRANSFER_OUT",
]
private func positionKey(_ owner: String, _ security: String) -> String { owner + "|" + security }
private func takeLots(_ p: inout Position, _ amount: Decimal) -> [Lot] {
  var left = amount
  var result: [Lot] = []
  while left > 0 && !p.lots.isEmpty {
    var lot = p.lots.removeFirst()
    if lot.shares <= 0 { continue }
    let taken = min(left, lot.shares)
    let cost = lot.cost.map { rounded($0 * taken / lot.shares) }
    let target = lot.targetCost.map { rounded($0 * taken / lot.shares) }
    result.append(Lot(shares: taken, cost: cost, targetCost: target))
    lot.shares -= taken
    if let c = lot.cost, let takenCost = cost { lot.cost = c - takenCost }
    if let c = lot.targetCost, let takenCost = target { lot.targetCost = c - takenCost }
    left -= taken
    if lot.shares > 0 { p.lots.insert(lot, at: 0) }
  }
  if left > 0 { result.append(Lot(shares: left, cost: nil, targetCost: nil)) }
  return result
}
private func priority(_ t: Transaction) -> Int {
  switch t.type {
  case "BUY", "DELIVERY_INBOUND": return 0
  case "TRANSFER_OUT": return 1
  case "TRANSFER_IN": return 2
  default: return 3
  }
}
private func explicitTime(_ t: Transaction) -> Bool {
  !transactionTimeKey(t.date).hasPrefix(localDay(t.date) + "T00:00:")
}
func orderedPortfolioTransactions(_ transactions: [Transaction]) -> [Transaction] {
  transactions.enumerated().sorted { a, b in
    let x = a.element
    let y = b.element
    let day1 = localDay(x.date)
    let day2 = localDay(y.date)
    if day1 != day2 { return day1 < day2 }
    if explicitTime(x) && explicitTime(y) {
      let xKey = transactionTimeKey(x.date)
      let yKey = transactionTimeKey(y.date)
      if xKey != yKey { return xKey < yKey }
      if !x.type.hasPrefix("TRANSFER_") || !y.type.hasPrefix("TRANSFER_") {
        return a.offset < b.offset
      }
    }
    let p = priority(x)
    let q = priority(y)
    return p == q ? a.offset < b.offset : p < q
  }.map(\.element)
}

public func calculateOverview(_ doc: PortfolioDocument, options: OverviewOptions) throws -> Overview
{
  try calculateOverview(doc, options: options, includePerformance: true)
}

/// The balance sheet can be published independently of historical performance.
func calculateOverviewSnapshot(_ doc: PortfolioDocument, options: OverviewOptions, rates: RateBook) throws -> Overview {
  try calculateOverview(doc, options: options, includePerformance: false, indexedRates: rates)
}

private func calculateOverview(_ doc: PortfolioDocument, options: OverviewOptions,
  includePerformance: Bool, indexedRates: RateBook? = nil
) throws -> Overview {
  try validateIdentifiers(doc)
  guard validDay(options.date) else { throw PortfolioCalculationError.invalidDate(options.date) }
  if let from = options.from, !validDay(from) { throw PortfolioCalculationError.invalidDate(from) }
  guard ["fifo", "movingAverage"].contains(options.costMethod) else {
    throw PortfolioCalculationError.unsupported("Unbekannte Einstandsmethode.")
  }
  let currency = options.currency ?? doc.baseCurrency
  let rates = try indexedRates ?? RateBook(doc.exchangeRates ?? [])
  var warnings: [String] = []
  let transactions = doc.transactions.filter { localDay($0.date) <= options.date }.sorted {
    transactionTimeKey($0.date) < transactionTimeKey($1.date)
  }
  for t in transactions where !validDay(localDay(t.date)) {
    throw PortfolioCalculationError.invalidDate(t.date)
  }
  let accounts = doc.accounts.filter { a in
    (options.accountId == nil || a.id == options.accountId)
      && (options.portfolioId == nil
        || (options.includeReferenceAccount
          && doc.portfolios.contains { p in
            p.id == options.portfolioId && p.referenceAccountId == a.id
          }))
  }
  var balances: [AccountBalance] = []
  for account in accounts {
    var amount: Decimal = 0
    for t in transactions where t.ownerType == "account" && t.ownerId == account.id {
      if t.currency != account.currency {
        warnings.append(
          "Fremdwährungsbuchung \(t.id) kann nicht dem Kontostand zugerechnet werden.")
        continue
      }
      let value = try decimal(t.amount)
      if incoming.contains(t.type) {
        amount += value
      } else if outgoing.contains(t.type) {
        amount -= value
      } else {
        warnings.append("Kontobuchung \(t.type) wird nicht berechnet.")
      }
    }
    balances.append(
      AccountBalance(
        accountId: account.id, name: account.name, currency: account.currency,
        balance: decimalString(amount)))
  }
  var positions: [String: Position] = [:]
  var moved: [String: [Lot]] = [:]
  var movedEarly: Set<String> = []
  var transferGroups: [String: [Transaction]] = [:]
  for transaction in doc.transactions {
    if let group = transaction.crossEntryId {
      transferGroups[group, default: []].append(transaction)
    }
  }
  var averages: [String: Average] = [:]
  var lastByPosition: [String: Transaction] = [:]
  var lastBySecurity: [String: Transaction] = [:]
  let securities = Dictionary(uniqueKeysWithValues: doc.securities.map { ($0.id, $0) })
  let portfolioTransactions = orderedPortfolioTransactions(
    transactions.filter { $0.ownerType == "portfolio" })
  for t in portfolioTransactions {
    guard let sid = t.securityId, let security = securities[sid] else {
      warnings.append("Depotbuchung \(t.id) ohne bekanntes Wertpapier.")
      continue
    }
    let key = positionKey(t.ownerId, sid)
    if let old = lastByPosition[key] {
      if try isLaterTransaction(t, old) { lastByPosition[key] = t }
    } else {
      lastByPosition[key] = t
    }
    if let old = lastBySecurity[sid] {
      if try isLaterTransaction(t, old) { lastBySecurity[sid] = t }
    } else {
      lastBySecurity[sid] = t
    }
    var position = positions[key] ?? Position(portfolioId: t.ownerId, securityId: sid)
    let shares = try decimal(t.shares)
    let amount = try decimal(t.amount)
    switch t.type {
    case "BUY", "DELIVERY_INBOUND":
      let localRate: Decimal? =
        amount == 0 ? 1 : rates.transactionRate(t, security.currency, security.currency)
      let targetRate: Decimal? =
        amount == 0 ? 1 : rates.transactionRate(t, security.currency, currency)
      position.shares += shares
      position.lots.append(
        Lot(
          shares: shares, cost: localRate.map { halfDown(amount * $0, scale: 2) },
          targetCost: targetRate.map { halfDown(amount * $0, scale: 2) }))
    case "TRANSFER_IN":
      position.shares += shares
      if let id = t.crossEntryId, let lots = moved[id],
        lots.reduce(Decimal(0), { $0 + $1.shares }) == shares
      {
        position.lots.append(contentsOf: lots)
        moved.removeValue(forKey: id)
      } else if let id = t.crossEntryId, let pair = transferGroups[id], pair.count == 2,
        let peer = pair.first(where: {
          $0.id != t.id && $0.ownerType == "portfolio" && $0.type == "TRANSFER_OUT"
        }),
        peer.ownerId != t.ownerId, peer.securityId == sid, validDay(localDay(peer.date)),
        (localDay(peer.date) <= options.date
          || (options.portfolioId == nil && options.costMethod == "fifo")),
        transactionTimeKey(peer.date) > transactionTimeKey(t.date),
        try decimal(peer.shares) == shares, shares > 0,
        !portfolioTransactions.contains(where: { other in
          other.securityId == sid && other.id != t.id && other.id != peer.id
            && transactionTimeKey(other.date) >= transactionTimeKey(t.date)
            && transactionTimeKey(other.date) <= transactionTimeKey(peer.date)
            && (transactionTimeKey(other.date) == transactionTimeKey(t.date)
              || transactionTimeKey(other.date) == transactionTimeKey(peer.date)
              || !["BUY", "SELL"].contains(other.type))
        }),
        var source = positions[positionKey(peer.ownerId, sid)],
        source.lots.reduce(Decimal(0), { $0 + $1.shares }) >= shares
      {
        // PP moves FIFO lots on TRANSFER_IN even when its paired OUT has a
        // later time, including a later day. Strictly intermediate purchases and
        // sales are processed after the move; tied and other operations remain guarded.
        let parts = takeLots(&source, shares)
        positions[positionKey(peer.ownerId, sid)] = source
        position.lots.append(contentsOf: parts)
        movedEarly.insert(id)
      } else {
        position.lots.append(Lot(shares: shares, cost: nil, targetCost: nil))
        position.warnings.append("Einstandswert des Depotübertrags ist nicht bestimmbar.")
      }
    case "SELL", "DELIVERY_OUTBOUND", "TRANSFER_OUT":
      position.shares -= shares
      if position.shares < 0 { position.hadShort = true }
      if t.type == "TRANSFER_OUT", let id = t.crossEntryId, movedEarly.remove(id) != nil {
        // The corresponding inbound already moved these lots above.
      } else {
        let consumed = takeLots(&position, shares)
        if t.type == "TRANSFER_OUT", let id = t.crossEntryId { moved[id] = consumed }
      }
    default: position.warnings.append("Buchung \(t.type) wird nicht unterstützt.")
    }
    positions[key] = position
    if options.costMethod == "movingAverage" && options.accountId == nil
      && (options.portfolioId == nil || options.portfolioId == t.ownerId)
    {
      var a = averages[sid] ?? Average()
      if options.portfolioId != nil && ["TRANSFER_IN", "TRANSFER_OUT"].contains(t.type) {
        a.cost = nil
        a.targetCost = nil
      } else if ["BUY", "DELIVERY_INBOUND"].contains(t.type) {
        let local: Decimal? =
          amount == 0 ? 1 : rates.transactionRate(t, security.currency, security.currency)
        let target: Decimal? =
          amount == 0 ? 1 : rates.transactionRate(t, security.currency, currency)
        a.shares += shares
        if let c = a.cost, let r = local {
          a.cost = c + halfDown(amount * r, scale: 2)
        } else {
          a.cost = nil
        }
        if let c = a.targetCost, let r = target {
          a.targetCost = c + halfDown(amount * r, scale: 2)
        } else {
          a.targetCost = nil
        }
      } else if ["SELL", "DELIVERY_OUTBOUND"].contains(t.type) {
        let remaining = a.shares - shares
        if remaining < 0 || a.shares <= 0 {
          a.cost = 0
          a.targetCost = 0
          a.shares = 0
        } else {
          if let c = a.cost { a.cost = rounded(c * remaining / a.shares) }
          if let c = a.targetCost { a.targetCost = rounded(c * remaining / a.shares) }
          a.shares = remaining
        }
      }
      averages[sid] = a
    }
  }
  let pendingTransferPositions: Set<String> = Set(movedEarly.flatMap { id in
    (transferGroups[id] ?? []).compactMap { transaction in
      transaction.securityId.map { positionKey(transaction.ownerId, $0) }
    }
  })
  var holdings: [Holding] = []
  for p in positions.values.sorted(by: {
    ($0.portfolioId, $0.securityId) < ($1.portfolioId, $1.securityId)
  })
  where options.accountId == nil
    && (options.portfolioId == nil || p.portfolioId == options.portfolioId) && p.shares != 0
  {
    guard let security = securities[p.securityId] else { continue }
    var hw = p.warnings
    if pendingTransferPositions.contains(positionKey(p.portfolioId, p.securityId)) {
      hw.append("Der Depotübertrag ist am Stichtag noch nicht ausgebucht: PP ordnet Einstandslose bereits dem Zieldepot zu, während die Stückbestände noch beide Buchungszeitpunkte widerspiegeln.")
    }
    if p.hadShort {
      hw.append(
        "PP-Einstandsmethode nach Leerverkauf: Deckungskäufe zählen zum Einstand; wirtschaftliche Eröffnungskosten stehen separat in der Handelsauswertung."
      )
    }
    let (price, derived) = try valuationQuote(
      security, options.date, last: lastByPosition[positionKey(p.portfolioId, p.securityId)],
      rates: rates)
    if derived { hw.append("Kurs aus der letzten Buchung abgeleitet.") }
    if let price, price.date > options.date {
      hw.append("Der erste verfügbare Kurs liegt nach dem Bewertungsdatum.")
    }
    let market: Decimal?
    if let price { market = rounded(p.shares * (try decimal(price.value))) } else { market = nil }
    if price == nil { hw.append("Kein Kurs zum Bewertungsdatum vorhanden.") }
    let basis: Decimal?
    if options.costMethod == "movingAverage" {
      if let avg = averages[p.securityId], let cost = avg.cost {
        let heldLots = p.lots.reduce(Decimal(0)) { $0 + $1.shares }
        basis = avg.shares > 0 ? rounded(cost * heldLots / avg.shares) : 0
      } else {
        basis = nil
      }
    } else if p.lots.contains(where: { $0.cost == nil })
      || hw.contains(where: { $0.hasPrefix("Buchung ") })
    {
      basis = nil
    } else {
      basis = p.lots.reduce(Decimal(0)) { $0 + ($1.cost ?? 0) }
    }
    if basis == nil { hw.append("Einstandswert ist nicht vollständig bestimmbar.") }
    let gain: Decimal? = if let market, let basis { market - basis } else { nil }
    let percent: Double? =
      if let gain, let basis, basis != 0 { asDouble(gain / basis * 100) } else { nil }
    let reportBasis: Decimal?
    if options.costMethod == "movingAverage" {
      if let avg = averages[p.securityId], let cost = avg.targetCost {
        let heldLots = p.lots.reduce(Decimal(0)) { $0 + $1.shares }
        reportBasis = avg.shares > 0 ? rounded(cost * heldLots / avg.shares) : 0
      } else {
        reportBasis = nil
      }
    } else if p.lots.contains(where: { $0.targetCost == nil })
      || hw.contains(where: { $0.hasPrefix("Buchung ") })
    {
      reportBasis = nil
    } else {
      reportBasis = p.lots.reduce(Decimal(0)) { $0 + ($1.targetCost ?? 0) }
    }
    var holding = Holding(
      securityId: p.securityId, name: security.name, currency: security.currency,
      shares: decimalString(p.shares), price: price?.value, value: market.map(decimalString),
      costBasis: basis.map(decimalString), gain: gain.map(decimalString), gainPercent: percent,
      portfolioId: p.portfolioId, warnings: hw)
    holding.costBasisInReportCurrency = reportBasis.map(decimalString)
    holdings.append(holding)
  }
  func convertSum(_ items: [(String, Decimal?)], _ label: String) -> Decimal? {
    var sum: Decimal = 0
    for (code, value) in items {
      guard let value else { return nil }
      if value == 0 { continue }
      guard let rate = rates.rate(code, currency, options.date) else {
        warnings.append("Wechselkurs \(code)/\(currency) zum \(options.date) fehlt (\(label)).")
        return nil
      }
      sum += halfDown(value * rate, scale: 2)
    }
    return sum
  }
  let cash = try convertSum(balances.map { ($0.currency, try decimal($0.balance)) }, "Konten")
  var joint: [String: (String, Decimal, String?)] = [:]
  for h in holdings {
    let q = try decimal(h.shares)
    if var row = joint[h.securityId] {
      row.1 += q
      joint[h.securityId] = row
    } else {
      let sec = securities[h.securityId]!
      let selected =
        options.portfolioId != nil
        ? lastByPosition[positionKey(options.portfolioId!, h.securityId)]
        : lastBySecurity[h.securityId]
      let (price, _) = try valuationQuote(sec, options.date, last: selected, rates: rates)
      joint[h.securityId] = (h.currency, q, price?.value)
    }
  }
  let securityValues = try joint.values.map { row -> (String, Decimal?) in
    guard let p = row.2 else { return (row.0, nil) }
    return (row.0, rounded(row.1 * (try decimal(p))))
  }
  let securityValue = convertSum(securityValues, "Wertpapiere")
  let chosen = positions.values.filter {
    options.accountId == nil
      && (options.portfolioId == nil || $0.portfolioId == options.portfolioId) && $0.shares != 0
  }
  let invested: Decimal?
  if options.costMethod == "movingAverage" {
    let heldSecurityIds = Set(chosen.map(\.securityId))
    let heldAverages = averages.filter { heldSecurityIds.contains($0.key) }.map(\.value)
    if heldAverages.contains(where: { $0.shares > 0 && $0.targetCost == nil }) {
      invested = nil
    } else {
      invested = heldAverages.reduce(Decimal(0)) {
        $0 + ($1.shares > 0 ? ($1.targetCost ?? 0) : 0)
      }
    }
  } else if chosen.contains(where: {
    $0.lots.contains(where: { $0.targetCost == nil })
      || $0.warnings.contains(where: { $0.hasPrefix("Buchung ") })
  }) {
    invested = nil
  } else {
    invested = chosen.reduce(Decimal(0)) {
      $0 + $1.lots.reduce(Decimal(0)) { $0 + ($1.targetCost ?? 0) }
    }
  }
  if invested == nil {
    warnings.append("Einstandswerte in der Berichtswährung sind unvollständig.")
  }
  let total: Decimal? = if let cash, let securityValue { cash + securityValue } else { nil }
  let gain: Decimal? = if let securityValue, let invested { securityValue - invested } else { nil }
  var earnings: Decimal = 0
  var earningsKnown = true
  let (scopedIncome, _, _) = scopedTransactions(doc, options)
  for t in scopedIncome
  where localDay(t.date) <= options.date && t.ownerType == "account"
    && ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"].contains(t.type)
    && (options.from == nil || localDay(t.date) > options.from!)
  {
    let value = try decimal(t.amount)
    if value == 0 { continue }
    guard let rate = rates.rate(t.currency, currency, localDay(t.date)) else {
      earningsKnown = false
      warnings.append("Erträge in \(t.currency) am \(localDay(t.date)) sind nicht umgerechnet.")
      continue
    }
    earnings += halfDown(value * rate * (t.type == "INTEREST_CHARGE" ? -1 : 1), scale: 2)
  }
  let performance = includePerformance ? try calculatePerformance(doc, options: options, rates: rates) : nil
  warnings.append(contentsOf: performance?.warnings ?? [])
  return Overview(
    date: options.date, baseCurrency: currency, totalValue: total.map(decimalString),
    securitiesValue: securityValue.map(decimalString), cashValue: cash.map(decimalString),
    invested: invested.map(decimalString), earnings: earningsKnown ? decimalString(earnings) : nil,
    gain: gain.map(decimalString),
    gainPercent: gain.flatMap { g in invested.flatMap { $0 == 0 ? nil : asDouble(g / $0 * 100) } },
    irr: performance?.irr, twr: performance?.twr, holdings: holdings, balances: balances,
    timeline: performance?.timeline ?? [], warnings: Array(Set(warnings)).sorted())
}
