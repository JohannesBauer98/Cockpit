import Foundation

private struct PeriodLot {
  var shares: Decimal
  var value: Decimal
}
private struct PeriodAverage {
  var shares: Decimal = 0
  var value: Decimal = 0
}
struct AttributionDetail {
  var realized: Decimal
  var unrealized: Decimal
  var currency: Decimal
  var realizedBySecurity: [String: Decimal]
  var unrealizedBySecurity: [String: Decimal]
}
func calculateAttributionDetail(_ doc: PortfolioDocument, options: OverviewOptions, rates: RateBook)
  throws -> AttributionDetail
{
  guard let from = options.from else {
    throw PortfolioCalculationError.unsupported("Berichtszeitraum fehlt.")
  }
  let target = options.currency ?? doc.baseCurrency
  let (scoped, accountIds, _) = scopedTransactions(doc, options)
  let txs = scoped.filter { localDay($0.date) <= options.date }.sorted {
    transactionTimeKey($0.date) < transactionTimeKey($1.date)
  }
  let securities = Dictionary(uniqueKeysWithValues: doc.securities.map { ($0.id, $0) })
  var positions: [String: Decimal] = [:]
  var lots: [String: [PeriodLot]] = [:]
  var groups: [String: [Transaction]] = [:]
  var lastStart: [String: Transaction] = [:]
  var lastEnd: [String: Transaction] = [:]
  var averages: [String: PeriodAverage] = [:]
  var shortBasis: [String: Decimal] = [:]
  var shortTransfers: Set<String> = []
  var realized: Decimal = 0
  var realizedBySecurity: [String: Decimal] = [:]
  var unrealizedBySecurity: [String: Decimal] = [:]
  let portfolioTransactions = orderedPortfolioTransactions(
    txs.filter { $0.ownerType == "portfolio" })
  for t in scoped { if let id = t.crossEntryId { groups[id, default: []].append(t) } }
  func key(_ p: String, _ s: String) -> String { p + "|" + s }
  func convert(_ amount: Decimal, _ from: String, _ date: String) throws -> Decimal {
    if amount == 0 { return 0 }
    guard let r = rates.rate(from, target, date) else {
      throw PortfolioCalculationError.unsupported("Wechselkurs \(from)/\(target) am \(date) fehlt.")
    }
    return halfDown(amount * r, scale: 2)
  }
  for t in portfolioTransactions {
    guard let sid = t.securityId else {
      throw PortfolioCalculationError.unsupported("Depotbuchung ohne Wertpapier.")
    }
    let k = key(t.ownerId, sid)
    if let old = lastEnd[k] {
      if try isLaterTransaction(t, old) { lastEnd[k] = t }
    } else {
      lastEnd[k] = t
    }
    if localDay(t.date) <= from {
      if let old = lastStart[k] {
        if try isLaterTransaction(t, old) { lastStart[k] = t }
      } else {
        lastStart[k] = t
      }
    }
  }
  for t in portfolioTransactions where localDay(t.date) <= from {
    guard let sid = t.securityId else {
      throw PortfolioCalculationError.unsupported("Depotbuchung ohne Wertpapier.")
    }
    let q = try decimal(t.shares)
    let k = key(t.ownerId, sid)
    if ["BUY", "DELIVERY_INBOUND", "TRANSFER_IN"].contains(t.type) {
      positions[k, default: 0] += q
    } else if ["SELL", "DELIVERY_OUTBOUND", "TRANSFER_OUT"].contains(t.type) {
      positions[k, default: 0] -= q
    } else {
      throw PortfolioCalculationError.unsupported("Unbekannte Depotbuchung \(t.type).")
    }
  }
  for (k, q) in positions where q != 0 {
    guard let pipe = k.firstIndex(of: "|"),
      let s = securities[String(k[k.index(after: pipe)...])]
    else { throw PortfolioCalculationError.unsupported("Eröffnungsbestand ist nicht bewertbar.") }
    let (found, _) = try valuationQuote(s, from, last: lastStart[k], rates: rates)
    guard let p = found else {
      throw PortfolioCalculationError.unsupported("Eröffnungsbestand ist nicht bewertbar.")
    }
    let value = rounded(q * (try decimal(p.value)))
    let converted = try convert(value, s.currency, from)
    if q < 0 {
      shortBasis[k] = converted
      continue
    }
    lots[k] = [PeriodLot(shares: q, value: converted)]
    let sid = String(k[k.index(after: pipe)...])
    var avg = averages[sid] ?? PeriodAverage()
    avg.shares += q
    avg.value += converted
    averages[sid] = avg
  }
  func take(_ key: String, _ quantity: Decimal) throws -> [PeriodLot] {
    var available = lots[key] ?? []
    guard available.reduce(Decimal(0), { $0 + $1.shares }) >= quantity else {
      throw PortfolioCalculationError.unsupported(
        "FIFO-Bestand für Verkauf oder Übertrag unvollständig.")
    }
    var left = quantity
    var parts: [PeriodLot] = []
    while left > 0 && !available.isEmpty {
      var lot = available.removeFirst()
      let q = min(left, lot.shares)
      let v = rounded(lot.value * q / lot.shares)
      parts.append(PeriodLot(shares: q, value: v))
      lot.shares -= q
      lot.value -= v
      left -= q
      if lot.shares > 0 { available.insert(lot, at: 0) }
    }
    lots[key] = available
    return parts
  }
  func gross(_ t: Transaction, _ security: Security) throws -> Decimal {
    var charges: Decimal = 0
    for u in t.units where u.type == "FEE" || u.type == "TAX" {
      guard u.currency == t.currency else {
        throw PortfolioCalculationError.unsupported("Fremdwährungseinheit in Buchung.")
      }
      charges += try decimal(u.amount)
    }
    let amount = try decimal(t.amount)
    let purchase = ["BUY", "DELIVERY_INBOUND", "TRANSFER_IN"].contains(t.type)
    let value = purchase ? amount - charges : amount + charges
    if t.currency == target { return value }
    if security.currency == target,
      let unit = t.units.first(where: { $0.type == "GROSS_VALUE" && $0.forexCurrency == target }),
      let fx = unit.forexAmount
    {
      return try decimal(fx)
    }
    return try convert(value, t.currency, localDay(t.date))
  }
  for t in portfolioTransactions where localDay(t.date) > from {
    guard let sid = t.securityId, let s = securities[sid] else {
      throw PortfolioCalculationError.unsupported("Depotbuchung ohne Wertpapier.")
    }
    let k = key(t.ownerId, sid)
    let q = try decimal(t.shares)
    guard q >= 0 else { throw PortfolioCalculationError.unsupported("Negative Stückzahl.") }
    let previous = positions[k] ?? 0
    // A negative position moves opposite to the securities in a PP transfer:
    // the receiving short has TRANSFER_OUT; the closing short has TRANSFER_IN.
    if t.type == "TRANSFER_OUT", previous <= 0, let group = t.crossEntryId,
      let peer = groups[group]?.first(where: {
        $0.id != t.id && $0.ownerType == "portfolio" && $0.type == "TRANSFER_IN"
      }),
      peer.securityId == sid, (positions[key(peer.ownerId, sid)] ?? 0) <= -q
    {
      positions[k] = previous - q
      shortBasis[k, default: 0] += 0
      shortTransfers.insert(group)
      continue
    }
    if t.type == "TRANSFER_IN", previous < 0, let group = t.crossEntryId,
      shortTransfers.contains(group),
      let peer = groups[group]?.first(where: {
        $0.id != t.id && $0.ownerType == "portfolio" && $0.type == "TRANSFER_OUT"
      }),
      peer.securityId == sid, q <= -previous
    {
      let transferred = rounded((shortBasis[k] ?? 0) * q / -previous)
      shortBasis[k, default: 0] -= transferred
      shortBasis[key(peer.ownerId, sid), default: 0] += transferred
      positions[k] = previous + q
      if positions[k] == 0 { shortBasis.removeValue(forKey: k) }
      shortTransfers.remove(group)
      continue
    }
    if previous < 0 {
      if ["BUY", "DELIVERY_INBOUND"].contains(t.type) {
        positions[k] = previous + q
        shortBasis[k, default: 0] += try gross(t, s)
        if let newShares = positions[k], newShares > 0 {
          let basis = shortBasis.removeValue(forKey: k) ?? 0
          if options.costMethod == "movingAverage" {
            var avg = averages[sid] ?? PeriodAverage()
            avg.shares += newShares
            avg.value += basis
            averages[sid] = avg
          } else {
            lots[k, default: []].append(PeriodLot(shares: newShares, value: basis))
          }
        } else if positions[k] == 0 {
          shortBasis.removeValue(forKey: k)
        }
        continue
      }
      if ["SELL", "DELIVERY_OUTBOUND"].contains(t.type) {
        positions[k] = previous - q
        continue
      }
      throw PortfolioCalculationError.unsupported(
        "Übertrag eines Leerverkaufs in der Erfolgsrechnung wird noch nicht unterstützt.")
    }
    if previous == 0 && ["SELL", "DELIVERY_OUTBOUND"].contains(t.type) {
      positions[k] = -q
      shortBasis[k] = 0
      continue
    }
    if previous > 0 && q > previous && ["SELL", "DELIVERY_OUTBOUND"].contains(t.type) {
      let proceeds = try gross(t, s)
      let gain: Decimal
      if options.costMethod == "movingAverage" {
        var avg = averages[sid] ?? PeriodAverage()
        if q > avg.shares {
          // PP resets the average and records no realized gain when a sale
          // exceeds the total shares held by the moving-average calculation.
          gain = 0
          avg.shares = 0
          avg.value = 0
        } else {
          guard avg.shares > 0 else {
            throw PortfolioCalculationError.unsupported(
              "Gleitender Einstand für Richtungswechsel unvollständig.")
          }
          let relieved = rounded(avg.value * q / avg.shares)
          gain = proceeds - relieved
          avg.shares -= q
          avg.value -= relieved
        }
        averages[sid] = avg
      } else {
        let parts = try take(k, previous)
        gain = parts.reduce(Decimal(0)) { $0 + rounded(proceeds * $1.shares / q) - $1.value }
      }
      realized += gain
      realizedBySecurity[sid, default: 0] += gain
      positions[k] = previous - q
      shortBasis[k] = 0
      continue
    }
    if options.costMethod == "movingAverage" {
      var avg = averages[sid] ?? PeriodAverage()
      if ["BUY", "DELIVERY_INBOUND"].contains(t.type) {
        positions[k, default: 0] += q
        avg.shares += q
        avg.value += try gross(t, s)
      } else if ["SELL", "DELIVERY_OUTBOUND"].contains(t.type) {
        positions[k, default: 0] -= q
        guard q <= avg.shares, avg.shares > 0 else {
          throw PortfolioCalculationError.unsupported(
            "Gleitender Einstand für Verkauf unvollständig.")
        }
        let relieved = rounded(avg.value * q / avg.shares)
        let gain = (try gross(t, s)) - relieved
        realized += gain
        realizedBySecurity[sid, default: 0] += gain
        avg.shares -= q
        avg.value -= relieved
      } else if t.type == "TRANSFER_OUT" {
        positions[k, default: 0] -= q
      } else if t.type == "TRANSFER_IN" {
        positions[k, default: 0] += q
      } else {
        throw PortfolioCalculationError.unsupported("Unbekannte Depotbuchung \(t.type).")
      }
      averages[sid] = avg
      continue
    }
    if ["BUY", "DELIVERY_INBOUND"].contains(t.type) {
      positions[k, default: 0] += q
      lots[k, default: []].append(PeriodLot(shares: q, value: try gross(t, s)))
    } else if ["SELL", "DELIVERY_OUTBOUND"].contains(t.type) {
      positions[k, default: 0] -= q
      let parts = try take(k, q)
      let proceeds = try gross(t, s)
      for part in parts {
        let gain = rounded(proceeds * part.shares / q) - part.value
        realized += gain
        realizedBySecurity[sid, default: 0] += gain
      }
    } else if t.type == "TRANSFER_OUT" {
      positions[k, default: 0] -= q
    } else if t.type == "TRANSFER_IN" {
      positions[k, default: 0] += q
      guard let id = t.crossEntryId,
        let peer = groups[id]?.first(where: {
          $0.id != t.id && $0.type == "TRANSFER_OUT" && $0.ownerType == "portfolio"
        }), peer.securityId == sid
      else { throw PortfolioCalculationError.unsupported("Depotübertrag ist nicht zugeordnet.") }
      lots[k, default: []].append(contentsOf: try take(key(peer.ownerId, sid), q))
    } else {
      throw PortfolioCalculationError.unsupported("Unbekannte Depotbuchung \(t.type).")
    }
  }
  var values: [String: Decimal] = [:]
  var remaining: [String: Decimal] = [:]
  for (k, q) in positions where q != 0 {
    guard let pipe = k.firstIndex(of: "|") else {
      throw PortfolioCalculationError.unsupported("Endbestand ist nicht bewertbar.")
    }
    let sid = String(k[k.index(after: pipe)...])
    guard let s = securities[sid] else {
      throw PortfolioCalculationError.unsupported("Endbestand ist nicht bewertbar.")
    }
    let (found, _) = try valuationQuote(s, options.date, last: lastEnd[k], rates: rates)
    guard let p = found else {
      throw PortfolioCalculationError.unsupported("Endbestand ist nicht bewertbar.")
    }
    values[sid, default: 0] += rounded(q * (try decimal(p.value)))
  }
  if options.costMethod == "movingAverage" {
    for (sid, average) in averages { remaining[sid] = average.value }
  } else {
    for (k, rows) in lots {
      guard let pipe = k.firstIndex(of: "|") else { continue }
      let sid = String(k[k.index(after: pipe)...])
      remaining[sid, default: 0] += rows.reduce(Decimal(0)) { $0 + $1.value }
    }
  }
  for (k, value) in shortBasis {
    guard let pipe = k.firstIndex(of: "|") else { continue }
    let sid = String(k[k.index(after: pipe)...])
    remaining[sid, default: 0] += value
  }
  var unrealized: Decimal = 0
  for (sid, value) in values {
    guard let s = securities[sid] else { continue }
    let gain = try convert(value, s.currency, options.date) - (remaining[sid] ?? 0)
    unrealized += gain
    unrealizedBySecurity[sid, default: 0] += gain
  }
  var currencyGain: Decimal = 0
  for account in doc.accounts where accountIds.contains(account.id) && account.currency != target {
    var balanceStart: Decimal = 0
    var balanceEnd: Decimal = 0
    let own = txs.filter { $0.ownerType == "account" && $0.ownerId == account.id }
    for t in own {
      let amount = try decimal(t.amount)
      let sign: Decimal
      if ["DEPOSIT", "SELL", "DIVIDENDS", "INTEREST", "TAX_REFUND", "FEES_REFUND", "TRANSFER_IN"]
        .contains(t.type)
      {
        sign = 1
      } else if ["REMOVAL", "BUY", "INTEREST_CHARGE", "TAXES", "FEES", "TRANSFER_OUT"].contains(
        t.type)
      {
        sign = -1
      } else {
        throw PortfolioCalculationError.unsupported("Unbekannte Kontobuchung \(t.type).")
      }
      balanceEnd += amount * sign
      if localDay(t.date) <= from {
        balanceStart += amount * sign
      } else {
        var amountTerm = try convert(amount, t.currency, localDay(t.date))
        if ["TRANSFER_IN", "TRANSFER_OUT"].contains(t.type) {
          guard let id = t.crossEntryId,
            let other = groups[id]?.first(where: { $0.id != t.id && $0.ownerType == "account" })
          else {
            throw PortfolioCalculationError.unsupported("Kontoübertrag ist nicht zugeordnet.")
          }
          if other.currency == target {
            amountTerm = try decimal(other.amount)
          } else {
            amountTerm = rounded(
              (amountTerm + (try convert(decimal(other.amount), other.currency, localDay(t.date))))
                / 2)
          }
        }
        currencyGain -= amountTerm * sign
      }
    }
    currencyGain +=
      try convert(balanceEnd, account.currency, options.date)
      - convert(balanceStart, account.currency, from)
  }
  return AttributionDetail(
    realized: realized, unrealized: unrealized, currency: currencyGain,
    realizedBySecurity: realizedBySecurity, unrealizedBySecurity: unrealizedBySecurity)
}
