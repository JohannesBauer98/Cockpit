import Foundation

public struct ClosedTrade: Codable, Sendable, Equatable {
  public var securityId: String
  public var portfolioId: String
  public var isLong: Bool
  public var start: String
  public var end: String
  public var shares: String
  public var currency: String
  public var entryValue: String?
  public var exitValue: String?
  public var profitLoss: String?
  var grossProfitLoss: String?
  public var returnPercent: Double?
  public var irr: Double?
  public var holdingDays: Int
  public var transactionIds: [String]
}
public struct OpenTrade: Codable, Sendable, Equatable {
  public var securityId: String
  public var portfolioId: String
  public var isLong: Bool
  public var start: String
  public var shares: String
  public var currency: String
  public var entryValue: String?
  public var marketValue: String?
  public var profitLoss: String?
  public var returnPercent: Double?
  public var irr: Double?
  public var holdingDays: Int
  public var transactionIds: [String]
}
public struct TradeCollection: Codable, Sendable, Equatable {
  public var trades: [ClosedTrade]
  public var openTrades: [OpenTrade]
  public var warnings: [String]
}
private struct TradeLot {
  var portfolioId: String
  var isLong: Bool
  var start: String
  var shares: Decimal
  var amount: Decimal
  var charges: [Decimal]?
  var grossForeign: Decimal?
  var currency: String
  var transactionId: String
  var rate: Decimal?
}
public func collectClosedTrades(_ doc: PortfolioDocument, options: OverviewOptions) throws
  -> TradeCollection
{
  try validateIdentifiers(doc)
  guard validDay(options.date) else { throw PortfolioCalculationError.invalidDate(options.date) }
  if let from = options.from, !validDay(from) { throw PortfolioCalculationError.invalidDate(from) }
  for t in doc.transactions where !validDay(localDay(t.date)) {
    throw PortfolioCalculationError.invalidDate(t.date)
  }
  // A cash-account-only report has no portfolio transactions.
  if options.accountId != nil { return TradeCollection(trades: [], openTrades: [], warnings: []) }
  let currency = options.currency ?? doc.baseCurrency
  let rates = try RateBook(doc.exchangeRates ?? [])
  let securities = Dictionary(uniqueKeysWithValues: doc.securities.map { ($0.id, $0) })
  var lots: [String: [TradeLot]] = [:]
  var groups: [String: [Transaction]] = [:]
  var warnings: [String] = []
  var trades: [ClosedTrade] = []
  for t in doc.transactions { if let id = t.crossEntryId { groups[id, default: []].append(t) } }
  func key(_ portfolio: String, _ security: String) -> String { portfolio + "|" + security }
  func priority(_ t: Transaction) -> Int {
    ["BUY", "DELIVERY_INBOUND"].contains(t.type) ? 0 : t.type.hasPrefix("TRANSFER_") ? 1 : 2
  }
  func timed(_ t: Transaction) -> Bool {
    !transactionTimeKey(t.date).hasPrefix(localDay(t.date) + "T00:00:")
  }
  let txs = doc.transactions.enumerated().filter {
    $0.element.ownerType == "portfolio" && localDay($0.element.date) <= options.date
  }.sorted { a, b in
    let x = a.element
    let y = b.element
    let d1 = localDay(x.date)
    let d2 = localDay(y.date)
    if d1 != d2 { return d1 < d2 }
    if timed(x) && timed(y) {
      let xKey = transactionTimeKey(x.date)
      let yKey = transactionTimeKey(y.date)
      return xKey == yKey ? a.offset < b.offset : xKey < yKey
    }
    let p = priority(x)
    let q = priority(y)
    return p == q ? a.offset < b.offset : p < q
  }.map(\.element)
  func consume(_ list: inout [TradeLot], _ amount: Decimal) -> [TradeLot]? {
    // PP re-sorts open lots by their original purchase date before closing or
    // transferring them; a transferred old lot may precede destination lots.
    list = list.enumerated().sorted { a, b in
      let left = a.element.start, right = b.element.start
      let leftDay = localDay(left), rightDay = localDay(right)
      if leftDay != rightDay { return leftDay < rightDay }
      let leftKey = transactionTimeKey(left), rightKey = transactionTimeKey(right)
      let leftTimed = !leftKey.hasPrefix(leftDay + "T00:00:")
      let rightTimed = !rightKey.hasPrefix(rightDay + "T00:00:")
      if leftTimed && rightTimed && leftKey != rightKey { return leftKey < rightKey }
      return a.offset < b.offset
    }.map(\.element)
    if list.reduce(Decimal(0), { $0 + $1.shares }) < amount { return nil }
    var left = amount
    var result: [TradeLot] = []
    while left > 0 && !list.isEmpty {
      var lot = list.removeFirst()
      let count = min(left, lot.shares)
      let value = count == lot.shares ? lot.amount : rounded(lot.amount * count / lot.shares)
      var piece = lot
      piece.shares = count
      piece.amount = value
      if let charges = lot.charges {
        piece.charges = charges.map { count == lot.shares ? $0 : rounded($0 * count / lot.shares) }
        lot.charges = zip(charges, piece.charges!).map(-)
      }
      if let foreign = lot.grossForeign {
        piece.grossForeign = count == lot.shares ? foreign : rounded(foreign * count / lot.shares)
        lot.grossForeign = foreign - piece.grossForeign!
      }
      result.append(piece)
      lot.shares -= count
      lot.amount -= value
      left -= count
      if lot.shares > 0 { list.insert(lot, at: 0) }
    }
    return result
  }
  func charges(_ t: Transaction) throws -> [Decimal]? {
    let units = t.units.filter { $0.type == "FEE" || $0.type == "TAX" }
    guard units.allSatisfy({ $0.currency == t.currency }) else { return nil }
    return try units.map { try decimal($0.amount) }
  }
  func grossForeign(_ t: Transaction, _ security: Security) throws -> Decimal? {
    guard t.currency != currency, security.currency == currency,
      let unit = t.units.first(where: { $0.type == "GROSS_VALUE" }),
      unit.forexCurrency == currency, let amount = unit.forexAmount
    else { return nil }
    return try decimal(amount)
  }
  for t in txs {
    guard let sid = t.securityId, let security = securities[sid] else {
      warnings.append("Depotbuchung \(t.id) ohne bekanntes Wertpapier.")
      continue
    }
    let quantity = try decimal(t.shares)
    let k = key(t.ownerId, sid)
    guard quantity > 0 else {
      warnings.append("Buchung \(t.id) hat keine positive Stückzahl.")
      continue
    }
    let isPurchase = ["BUY", "DELIVERY_INBOUND"].contains(t.type)
    let isSale = ["SELL", "DELIVERY_OUTBOUND"].contains(t.type)
    if isPurchase || isSale {
      let current = lots[k] ?? []
      if current.isEmpty || current[0].isLong == isPurchase {
        lots[k, default: []].append(
          TradeLot(
            portfolioId: t.ownerId, isLong: isPurchase, start: t.date, shares: quantity,
            amount: try decimal(t.amount), charges: try charges(t),
            grossForeign: try grossForeign(t, security), currency: t.currency, transactionId: t.id,
            rate: (try decimal(t.amount)) == 0
              ? 1 : rates.transactionRate(t, security.currency, currency)))
        continue
      }
    }
    if t.type == "TRANSFER_OUT" { continue }
    if t.type == "TRANSFER_IN" {
      guard let group = t.crossEntryId,
        let peer = groups[group]?.first(where: {
          $0.id != t.id && $0.ownerType == "portfolio" && $0.type == "TRANSFER_OUT"
        }), peer.securityId == sid
      else {
        warnings.append("Depotübertrag \(t.id) ist nicht zugeordnet.")
        continue
      }
      let sourceKey = key(peer.ownerId, sid)
      if let first = lots[k]?.first, !first.isLong {
        // A short moves in the opposite direction to the securities.
        guard lots[sourceKey]?.first?.isLong != true else {
          warnings.append("Depotübertrag \(t.id) trifft auf einen gegenläufigen Bestand.")
          continue
        }
        var shortLots = lots[k] ?? []
        guard let moved = consume(&shortLots, quantity) else {
          warnings.append("Depotübertrag \(t.id) überschreitet den verfügbaren Short-Bestand.")
          continue
        }
        lots[k] = shortLots
        lots[sourceKey, default: []].append(
          contentsOf: moved.map {
            var x = $0
            x.portfolioId = peer.ownerId
            return x
          })
        continue
      }
      guard lots[k]?.first?.isLong != false else {
        warnings.append("Depotübertrag \(t.id) trifft auf einen gegenläufigen Bestand.")
        continue
      }
      var source = lots[sourceKey] ?? []
      guard source.first?.isLong != false else {
        warnings.append("Depotübertrag \(t.id) trifft auf einen gegenläufigen Bestand.")
        continue
      }
      guard let moved = consume(&source, quantity) else {
        warnings.append("Depotübertrag \(t.id) überschreitet den verfügbaren FIFO-Bestand.")
        continue
      }
      lots[sourceKey] = source
      lots[k, default: []].append(
        contentsOf: moved.map {
          var x = $0
          x.portfolioId = t.ownerId
          return x
        })
      continue
    }
    guard isPurchase || isSale else {
      warnings.append("Depotbuchung \(t.type) wird nicht unterstützt.")
      continue
    }
    var available = lots[k] ?? []
    let closeQuantity = min(quantity, available.reduce(Decimal(0)) { $0 + $1.shares })
    guard closeQuantity > 0, let consumed = consume(&available, closeQuantity) else {
      warnings.append("Handel \(t.id) kann nicht zugeordnet werden.")
      continue
    }
    let fullAmount = try decimal(t.amount)
    let closingAmount =
      closeQuantity == quantity ? fullAmount : rounded(fullAmount * closeQuantity / quantity)
    if closeQuantity < quantity {
      available.append(
        TradeLot(
          portfolioId: t.ownerId, isLong: isPurchase, start: t.date,
          shares: quantity - closeQuantity, amount: fullAmount - closingAmount, charges: nil,
          grossForeign: nil,
          currency: t.currency, transactionId: t.id,
          rate: fullAmount == 0 ? 1 : rates.transactionRate(t, security.currency, currency)))
    }
    lots[k] = available
    if options.portfolioId != nil && options.portfolioId != t.ownerId
      || options.from != nil && localDay(t.date) <= options.from!
    {
      continue
    }
    var entry: Decimal = 0
    var known = true
    var flows: [(String, Double)] = []
    for lot in consumed {
      guard let rate = lot.rate else {
        known = false
        continue
      }
      let amount = halfDown(lot.amount * rate, scale: 2)
      entry += amount
      flows.append((localDay(lot.start), -asDouble(amount)))
    }
    let exit: Decimal?
    if let rate: Decimal = closingAmount == 0
      ? 1 : rates.transactionRate(t, security.currency, currency)
    {
      exit = halfDown(closingAmount * rate, scale: 2)
      flows.append((localDay(t.date), asDouble(exit!)))
    } else {
      exit = nil
      known = false
    }
    if !known { warnings.append("Wechselkurs für Handel \(t.id) fehlt.") }
    let isLong = consumed.first?.isLong ?? true
    if consumed.contains(where: { transactionTimeKey($0.start) > transactionTimeKey(t.date) }) {
      warnings.append(
        "Handel \(t.id) hat eine von PP widersprüchlich ausgewertete Mitternachtsreihenfolge.")
    }
    if !isLong && known, let exit {
      if !flows.isEmpty { flows.removeLast() }
      flows.append((localDay(t.date), asDouble(entry - exit)))
      flows.append((localDay(t.date), asDouble(entry)))
    }
    let profit: Decimal? = if known, let exit { isLong ? exit - entry : entry - exit } else { nil }
    var grossEntry: Decimal = 0
    var grossKnown = closeQuantity == quantity
    for lot in consumed {
      if let foreign = lot.grossForeign {
        grossEntry += foreign
        continue
      }
      guard let charge = lot.charges, let rate = lot.rate else {
        grossKnown = false
        continue
      }
      let sum = charge.reduce(Decimal(0), +)
      grossEntry += halfDown((lot.amount + (isLong ? -sum : sum)) * rate, scale: 2)
    }
    let grossExit: Decimal?
    if let foreign = try grossForeign(t, security) {
      grossExit = foreign
    } else if let charge = try charges(t),
      let rate = rates.transactionRate(t, security.currency, currency)
    {
      let sum = charge.reduce(Decimal(0), +)
      grossExit = halfDown((closingAmount + (isLong ? sum : -sum)) * rate, scale: 2)
    } else {
      grossExit = nil
      grossKnown = false
    }
    let grossProfit: Decimal? =
      grossKnown ? grossExit.map { isLong ? $0 - grossEntry : grossEntry - $0 } : nil
    let duration = consumed.reduce(Decimal(0)) { sum, lot in
      let n = parseDay(localDay(t.date))!.timeIntervalSince(parseDay(localDay(lot.start))!) / 86400
      return sum + lot.shares * Decimal(n)
    }
    let irr = known ? solveIRR(flows).map { $0 * 100 } : nil
    trades.append(
      ClosedTrade(
        securityId: sid, portfolioId: t.ownerId, isLong: isLong,
        start: consumed.first?.start ?? t.date, end: t.date, shares: decimalString(closeQuantity),
        currency: currency, entryValue: known ? decimalString(entry) : nil,
        exitValue: exit.map(decimalString), profitLoss: profit.map(decimalString),
        grossProfitLoss: grossProfit.map(decimalString),
        returnPercent: profit.flatMap { entry == 0 ? nil : asDouble($0 / entry * 100) }, irr: irr,
        holdingDays: NSDecimalNumber(decimal: rounded(duration / closeQuantity, scale: 0)).intValue,
        transactionIds: consumed.map(\.transactionId) + [t.id]))
  }
  var openTrades: [OpenTrade] = []
  for (k, open) in lots where !open.isEmpty {
    guard let pipe = k.firstIndex(of: "|") else { continue }
    let owner = String(k[..<pipe])
    let sid = String(k[k.index(after: pipe)...])
    if let selected = options.portfolioId, owner != selected { continue }
    guard let security = securities[sid] else { continue }
    let shares = open.reduce(Decimal(0)) { $0 + $1.shares }
    guard shares > 0 else { continue }
    let isLong = open[0].isLong
    var entry: Decimal = 0
    var known = true
    var flows: [(String, Double)] = []
    for lot in open {
      guard let rate = lot.rate else {
        known = false
        continue
      }
      let value = halfDown(lot.amount * rate, scale: 2)
      entry += value
      flows.append((localDay(lot.start), -asDouble(value)))
    }
    let entryKnown = known
    let market: Decimal?
    if let price = quote(security, options.date),
      let rate = rates.rate(security.currency, currency, options.date)
    {
      market = halfDown(rounded(shares * (try decimal(price.value))) * rate, scale: 2)
    } else {
      market = nil
      known = false
      warnings.append("Kurs oder Wechselkurs für offenen Handel fehlt.")
    }
    if let market {
      flows.append((options.date, asDouble(isLong ? market : entry - market)))
      if !isLong { flows.append((options.date, asDouble(entry))) }
    }
    let gain: Decimal? =
      if known, let market { isLong ? market - entry : entry - market } else { nil }
    let duration = open.reduce(Decimal(0)) { sum, lot in
      sum + lot.shares
        * Decimal(parseDay(options.date)!.timeIntervalSince(parseDay(localDay(lot.start))!) / 86400)
    }
    openTrades.append(
      OpenTrade(
        securityId: sid, portfolioId: owner, isLong: isLong, start: open.map(\.start).min()!,
        shares: decimalString(shares), currency: currency,
        entryValue: entryKnown ? decimalString(entry) : nil, marketValue: market.map(decimalString),
        profitLoss: gain.map(decimalString),
        returnPercent: gain.flatMap { entry == 0 ? nil : asDouble($0 / entry * 100) },
        irr: known ? solveIRR(flows).map { $0 * 100 } : nil,
        holdingDays: NSDecimalNumber(decimal: rounded(duration / shares, scale: 0)).intValue,
        transactionIds: open.map(\.transactionId)))
  }
  openTrades.sort { ($0.portfolioId, $0.securityId) < ($1.portfolioId, $1.securityId) }
  return TradeCollection(
    trades: trades, openTrades: openTrades, warnings: Array(Set(warnings)).sorted())
}
/// PP dashboard weights each intersecting trade's holding days by its entry value.
public func calculateAverageHoldingPeriod(_ collection: TradeCollection) -> Double? {
  guard collection.warnings.isEmpty else { return nil }
  var weighted: Decimal = 0
  var total: Decimal = 0
  for trade in collection.trades {
    guard let text = trade.entryValue, let value = try? decimal(text) else { return nil }
    weighted += value * Decimal(trade.holdingDays)
    total += value
  }
  for trade in collection.openTrades {
    guard let text = trade.entryValue, let value = try? decimal(text) else { return nil }
    weighted += value * Decimal(trade.holdingDays)
    total += value
  }
  return total > 0 ? asDouble(weighted / total) : nil
}
