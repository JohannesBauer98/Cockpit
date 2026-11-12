import Foundation

// PP uses MathContext(10, HALF_UP) in ClientFilterHelper.value and HALF_EVEN
// for the final scaled integer; transaction units use Math.round(double).
func ppPrecision10(_ value: Decimal) -> Decimal {
  if value == 0 { return 0 }
  let text = NSDecimalNumber(decimal: value < 0 ? -value : value).stringValue
  let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
  let whole = String(pieces[0]).drop(while: { $0 == "0" })
  let exponent: Int
  if !whole.isEmpty {
    exponent = whole.count - 1
  } else {
    let fraction = pieces.count > 1 ? String(pieces[1]) : ""
    exponent = -(fraction.prefix(while: { $0 == "0" }).count + 1)
  }
  return rounded(value, scale: Int16(max(-128, min(127, 9 - exponent))))
}
private func ppWeightedInteger(_ value: Decimal, _ weight: Decimal) -> Decimal {
  let product = ppPrecision10(value * weight)
  let quotient = ppPrecision10(product / 10000)
  return rounded(quotient, scale: 0, mode: .bankers)
}
private func ppWeightedUnitInteger(_ value: Decimal, _ weight: Decimal) -> Decimal {
  let weightDouble = NSDecimalNumber(decimal: ppPrecision10(weight / 10000)).doubleValue
  let raw = NSDecimalNumber(decimal: value).doubleValue * weightDouble
  return NSDecimalNumber(value: floor(raw + 0.5)).decimalValue
}

func weightedPortfolioGroup(_ document: PortfolioDocument, group: PortfolioGroup) throws
  -> PortfolioDocument
{
  let accountIds = Set(group.accountIds)
  let portfolioIds = Set(group.portfolioIds)
  let accountsById = Dictionary(uniqueKeysWithValues: document.accounts.map { ($0.id, $0) })
  let portfoliosById = Dictionary(uniqueKeysWithValues: document.portfolios.map { ($0.id, $0) })
  var allocated = Set(document.transactions.map(\.id))
  func unique(_ id: String, _ suffix: String) -> String {
    var candidate = id + ":weighted-" + suffix
    while allocated.contains(candidate) { candidate += ":" }
    allocated.insert(candidate)
    return candidate
  }
  func scaled(_ original: Transaction, _ w: Decimal) throws -> Transaction {
    if w == 10000 { return original }
    var copy = original
    copy.amount = decimalString(ppWeightedInteger((try decimal(original.amount)) * 100, w) / 100)
    copy.shares = decimalString(
      ppWeightedInteger((try decimal(original.shares)) * 100_000_000, w) / 100_000_000)
    copy.units = try original.units.map { unit in
      var u = unit
      u.amount = decimalString(ppWeightedUnitInteger((try decimal(unit.amount)) * 100, w) / 100)
      if let foreign = unit.forexAmount {
        u.forexAmount = decimalString(ppWeightedUnitInteger((try decimal(foreign)) * 100, w) / 100)
      }
      return u
    }
    return copy
  }
  func single(_ original: Transaction, _ w: Decimal, _ type: String) throws -> Transaction {
    var t = try scaled(original, w)
    t.type = type
    t.crossEntryId = nil
    if t.ownerType == "account", t.type != original.type {
      t.securityId = nil
      t.units = []
    }
    return t
  }
  var pairs: [String: [Transaction]] = [:]
  for t in document.transactions { if let id = t.crossEntryId { pairs[id, default: []].append(t) } }
  func peer(_ t: Transaction) -> Transaction? {
    t.crossEntryId.flatMap { pairs[$0]?.first(where: { $0.id != t.id }) }
  }
  var output: [Transaction] = []
  var used: Set<String> = []
  var processedReferenceTx: Set<String> = []
  var syntheticAccounts: Set<String> = []
  var securityWeight: [String: [String: Int]] = [:]
  let selectedPortfolios = group.portfolioIds.compactMap { portfoliosById[$0] }
  for portfolio in selectedPortfolios {
    let pw = Decimal(group.portfolioWeight(portfolio.id))
    for t in document.transactions where t.ownerType == "portfolio" && t.ownerId == portfolio.id {
      if let sid = t.securityId {
        used.insert(sid)
        if let ref = portfolio.referenceAccountId {
          securityWeight[ref, default: [:]][sid] = max(
            securityWeight[ref]?[sid] ?? 0, group.portfolioWeight(portfolio.id))
        }
      }
      let other = peer(t)
      if ["BUY", "SELL"].contains(t.type), let other, other.ownerType == "account",
        accountIds.contains(other.ownerId)
      {
        let aw = Decimal(group.accountWeight(other.ownerId))
        let pAmount = ppWeightedInteger((try decimal(t.amount)) * 100, pw)
        let aAmount = ppWeightedInteger((try decimal(t.amount)) * 100, aw)
        let common = min(pAmount, aAmount)
        let cw = pAmount == 0 ? pw : ppPrecision10(ppPrecision10(common / pAmount) * pw)
        var p = try scaled(t, cw)
        p.amount = decimalString(common / 100)
        var a = p
        a.id = other.id
        a.ownerType = "account"
        a.ownerId = other.ownerId
        a.shares = "0"
        a.units = []
        a.sourcePath = nil
        output.append(p)
        output.append(a)
        if aAmount > common {
          var extra = a
          extra.id = unique(other.id, "cash")
          extra.crossEntryId = nil
          extra.type = t.type == "BUY" ? "REMOVAL" : "DEPOSIT"
          extra.amount = decimalString((aAmount - common) / 100)
          extra.securityId = nil
          output.append(extra)
        }
        if pAmount > common {
          var extra = try scaled(t, pw - cw)
          extra.id = unique(t.id, "security")
          extra.crossEntryId = nil
          extra.type = t.type == "BUY" ? "DELIVERY_INBOUND" : "DELIVERY_OUTBOUND"
          extra.amount = decimalString((pAmount - common) / 100)
          output.append(extra)
        }
      } else if ["TRANSFER_IN", "TRANSFER_OUT"].contains(t.type), let other,
        other.ownerType == "portfolio", portfolioIds.contains(other.ownerId)
      {
        guard t.type == "TRANSFER_IN" else { continue }
        let source = other
        let sw = Decimal(group.portfolioWeight(source.ownerId))
        let tw = pw
        let common = min(sw, tw)
        var out = try scaled(source, common)
        out.units = []
        var inbound = out
        inbound.id = t.id
        inbound.ownerId = t.ownerId
        inbound.type = "TRANSFER_IN"
        inbound.sourcePath = nil
        output.append(out)
        output.append(inbound)
        if sw > common {
          var excess = try single(source, sw - common, "DELIVERY_OUTBOUND")
          excess.id = unique(source.id, "transfer-out")
          output.append(excess)
        }
        if tw > common {
          var excess = try single(source, tw - common, "DELIVERY_INBOUND")
          excess.id = unique(t.id, "transfer-in")
          excess.ownerId = t.ownerId
          output.append(excess)
        }
      } else {
        let type: String
        switch t.type {
        case "BUY", "TRANSFER_IN": type = "DELIVERY_INBOUND"
        case "SELL", "TRANSFER_OUT": type = "DELIVERY_OUTBOUND"
        default: type = t.type
        }
        output.append(try single(t, pw, type))
      }
    }
    if let ref = portfolio.referenceAccountId, !accountIds.contains(ref), accountsById[ref] != nil {
      syntheticAccounts.insert(ref)
      for t in document.transactions
      where t.ownerType == "account" && t.ownerId == ref
        && t.securityId.map({ used.contains($0) }) == true
      {
        let withdraw = ["DIVIDENDS", "TAX_REFUND", "FEES_REFUND"].contains(t.type)
        let deposit = ["TAXES", "FEES"].contains(t.type)
        guard (withdraw || deposit) && processedReferenceTx.insert(t.id).inserted else { continue }
        var income = try scaled(t, pw)
        income.crossEntryId = nil
        output.append(income)
        var offset = income
        offset.id = unique(t.id, "income-offset")
        offset.type = withdraw ? "REMOVAL" : "DEPOSIT"
        offset.securityId = nil
        offset.units = []
        offset.crossEntryId = nil
        output.append(offset)
      }
    }
  }
  for accountId in group.accountIds {
    let aw = Decimal(group.accountWeight(accountId))
    for t in document.transactions where t.ownerType == "account" && t.ownerId == accountId {
      let other = peer(t)
      if ["BUY", "SELL"].contains(t.type), let other, other.ownerType == "portfolio",
        portfolioIds.contains(other.ownerId)
      {
        continue
      }
      if ["TRANSFER_IN", "TRANSFER_OUT"].contains(t.type), let other, other.ownerType == "account",
        accountIds.contains(other.ownerId)
      {
        guard t.type == "TRANSFER_IN" else { continue }
        let source = other
        let sw = Decimal(group.accountWeight(source.ownerId))
        let tw = aw
        let common = min(sw, tw)
        var out = try scaled(source, common)
        var inbound = try scaled(t, common)
        out.date = source.date
        inbound.date = source.date
        inbound.note = source.note
        out.shares = "0"
        inbound.shares = "0"
        if sw != 10000 || tw != 10000 { out.units = [] }
        inbound.units = []
        output.append(out)
        output.append(inbound)
        if sw > common {
          var extra = try single(source, sw - common, "REMOVAL")
          extra.id = unique(source.id, "cash-out")
          output.append(extra)
        }
        if tw > common {
          var extra = try single(t, tw - common, "DEPOSIT")
          extra.id = unique(t.id, "cash-in")
          output.append(extra)
        }
        continue
      }
      if ["BUY", "TRANSFER_OUT"].contains(t.type) {
        output.append(try single(t, aw, "REMOVAL"))
        continue
      }
      if ["SELL", "TRANSFER_IN"].contains(t.type) {
        output.append(try single(t, aw, "DEPOSIT"))
        continue
      }
      let incomeTypes = ["DIVIDENDS", "TAX_REFUND", "FEES_REFUND", "TAXES", "FEES"]
      if incomeTypes.contains(t.type), let sid = t.securityId {
        let credit = ["DIVIDENDS", "TAX_REFUND", "FEES_REFUND"].contains(t.type)
        if !used.contains(sid) {
          output.append(try single(t, aw, credit ? "DEPOSIT" : "REMOVAL"))
          continue
        }
        let sw = Decimal(securityWeight[accountId]?[sid] ?? group.accountWeight(accountId))
        var securityPart = try scaled(t, sw)
        securityPart.crossEntryId = nil
        output.append(securityPart)
        let amount = try decimal(t.amount) * 100
        let delta = ppWeightedInteger(amount, aw) - ppWeightedInteger(amount, sw)
        if delta != 0 {
          var extra = t
          extra.id = unique(t.id, "income-delta")
          extra.type = (delta > 0) != (!credit) ? "DEPOSIT" : "REMOVAL"
          extra.amount = decimalString((delta < 0 ? -delta : delta) / 100)
          extra.shares = "0"
          extra.securityId = nil
          extra.units = []
          extra.crossEntryId = nil
          output.append(extra)
        }
      } else {
        output.append(try scaled(t, aw))
      }
    }
  }
  var filtered = document
  filtered.accounts = document.accounts.filter {
    accountIds.contains($0.id) || syntheticAccounts.contains($0.id)
  }
  filtered.portfolios = selectedPortfolios
  filtered.transactions = output
  filtered.rawXml = nil
  filtered.plans = []
  filtered.dashboards = []
  filtered.watchlists = []
  return filtered
}
