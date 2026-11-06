import Foundation

public enum PaymentMode: String, Codable, Sendable, CaseIterable {
  case dividends = "DIVIDENDS"
  case interest = "INTEREST"
  case earnings = "EARNINGS"
  case taxes = "TAXES"
  case fees = "FEES"
  case saving = "SAVING"
  case trades = "TRADES"
  case all = "ALL"
}
public struct PaymentEntry: Codable, Sendable, Equatable {
  public var vehicleId: String
  public var date: String
  public var amount: String?
  public var transactionId: String?
}
public struct PaymentReport: Codable, Sendable, Equatable {
  public var currency: String
  public var entries: [PaymentEntry]
  public var warnings: [String]
}

/// Individual PP PaymentsView values; start is exclusive and end inclusive.
/// A missing historical rate or unusable unit yields an unknown entry, not zero.
public func calculatePayments(
  _ document: PortfolioDocument, options: OverviewOptions, mode: PaymentMode, gross: Bool
) throws -> PaymentReport {
  try validateIdentifiers(document)
  guard validDay(options.date) else { throw PortfolioCalculationError.invalidDate(options.date) }
  if let from = options.from, !validDay(from) { throw PortfolioCalculationError.invalidDate(from) }
  if mode == .trades || mode == .all, let portfolioId = options.portfolioId,
    document.transactions.contains(where: {
      $0.ownerType == "portfolio" && $0.ownerId == portfolioId && $0.type.hasPrefix("TRANSFER_")
    })
  {
    guard options.accountId == nil,
      let portfolio = document.portfolios.first(where: { $0.id == portfolioId })
    else {
      throw PortfolioCalculationError.unsupported("Depotfilter für Handelszahlungen ist ungültig.")
    }
    let accountIds =
      options.includeReferenceAccount ? portfolio.referenceAccountId.map { [$0] } ?? [] : []
    let group = PortfolioGroup(
      id: "scope", name: "scope", portfolioIds: [portfolioId], accountIds: accountIds)
    let filtered = try filteredPortfolioGroup(document, group: group)
    var adjusted = options
    adjusted.portfolioId = nil
    return try calculatePayments(filtered, options: adjusted, mode: mode, gross: gross)
  }
  let currency = options.currency ?? document.baseCurrency
  let rates = try RateBook(document.exchangeRates ?? [])
  let (transactions, _, _) = scopedTransactions(document, options)
  var entries: [PaymentEntry] = []
  var warnings: [String] = []
  func unitSum(_ transaction: Transaction, types: Set<String>) throws -> Decimal? {
    var sum: Decimal = 0
    for unit in transaction.units where types.contains(unit.type) {
      guard unit.currency == transaction.currency else {
        warnings.append(
          "Gebühren oder Steuern in abweichender Währung bei Buchung \(transaction.id).")
        return nil
      }
      sum += try decimal(unit.amount)
    }
    return sum
  }
  func converted(_ value: Decimal?, _ transaction: Transaction, _ day: String) -> String? {
    guard let value else { return nil }
    if value == 0 { return "0" }
    guard let rate = rates.rate(transaction.currency, currency, day) else {
      warnings.append("Wechselkurs \(transaction.currency)/\(currency) am \(day) fehlt.")
      return nil
    }
    return decimalString(halfDown(value * rate, scale: 2))
  }
  if mode == .trades || mode == .all {
    guard ["fifo", "movingAverage"].contains(options.costMethod) else {
      throw PortfolioCalculationError.unsupported("Unbekannte Einstandsmethode.")
    }
    let selectedPortfolioIds = Set(
      transactions.filter { $0.ownerType == "portfolio" }.map(\.ownerId))
    let portfolioRows = document.transactions.filter {
      $0.ownerType == "portfolio" && selectedPortfolioIds.contains($0.ownerId)
        && localDay($0.date) <= options.date
    }
    guard
      options.portfolioId == nil
        || !portfolioRows.contains(where: { $0.type.hasPrefix("TRANSFER_") })
    else {
      throw PortfolioCalculationError.unsupported(
        "Handelsergebnisse mit Depotüberträgen sind in der Zahlungsübersicht noch nicht unterstützt."
      )
    }
    for row in portfolioRows {
      if row.type.hasPrefix("TRANSFER_") { continue }
      guard let security = document.securities.first(where: { $0.id == row.securityId }) else {
        throw PortfolioCalculationError.unsupported("Wertpapier für Handel fehlt.")
      }
      if row.currency != currency && security.currency == currency,
        let grossUnit = row.units.first(where: { $0.type == "GROSS_VALUE" })
      {
        guard grossUnit.forexCurrency == currency, let amount = grossUnit.forexAmount,
          (try? decimal(amount)) != nil, let rateText = grossUnit.exchangeRate,
          let rate = try? decimal(rateText), rate > 0
        else {
          throw PortfolioCalculationError.unsupported(
            "Fremdwährungsbrutto des Handels ist unvollständig.")
        }
      }
      guard rates.rate(row.currency, currency, localDay(row.date)) != nil else {
        throw PortfolioCalculationError.unsupported("Wechselkurs für Handel fehlt.")
      }
    }
    var securityOwners: [String: Set<String>] = [:]
    for row in portfolioRows {
      if let id = row.securityId { securityOwners[id, default: []].insert(row.ownerId) }
    }
    guard options.portfolioId == nil || !securityOwners.values.contains(where: { $0.count > 1 })
    else {
      throw PortfolioCalculationError.unsupported(
        "Handelsergebnisse desselben Wertpapiers in mehreren Depots sind in der Zahlungsübersicht noch nicht unterstützt."
      )
    }
    if options.accountId == nil {
      let collection = try collectClosedTrades(document, options: options)
      let transferredSecurities = Set(
        portfolioRows.filter { $0.type.hasPrefix("TRANSFER_") }.compactMap(\.securityId))
      let shortSecurities = Set(
        collection.trades.filter { !$0.isLong }.map(\.securityId)
          + collection.openTrades.filter { !$0.isLong }.map(\.securityId))
      if !transferredSecurities.isDisjoint(with: shortSecurities) {
        throw PortfolioCalculationError.unsupported(
          "Handelsergebnisse mit Short-Depotüberträgen sind noch nicht unterstützt.")
      }
      guard collection.warnings.isEmpty else {
        throw PortfolioCalculationError.unsupported(
          "Handelsergebnisse sind unvollständig: " + collection.warnings.joined(separator: "; "))
      }
      var averageProfits: [String: Decimal] = [:]
      if options.costMethod == "movingAverage" {
        guard collection.trades.allSatisfy({ $0.grossProfitLoss != nil }) else {
          throw PortfolioCalculationError.unsupported(
            "Handelsrichtungswechsel innerhalb einer Buchung sind in der Zahlungsübersicht noch nicht unterstützt."
          )
        }
        // PP tracks two distinct quantities after a covered short: the
        // cost-calculation shares and the actual snapshot shares. The covered
        // short's buy remains in the former even when the latter returns to zero.
        var averages: [String: (shares: Decimal, actualShares: Decimal, cost: Decimal)] = [:]
        var historicalShortSecurities: Set<String> = []
        var historicalLongSecurities: Set<String> = []
        let longTrades = collection.trades.filter(\.isLong)
        let longTradeSecurities = Set(longTrades.map(\.securityId))
        let longClosingIds = Set(longTrades.compactMap { $0.transactionIds.last })
        let ordered = orderedPortfolioTransactions(portfolioRows)
        var lastClosingIndex: [String: Int] = [:]
        for (index, row) in ordered.enumerated() where longClosingIds.contains(row.id) {
          if let sid = row.securityId { lastClosingIndex[sid] = index }
        }
        for (index, row) in ordered.enumerated() {
          if row.type.hasPrefix("TRANSFER_") { continue }
          guard let sid = row.securityId, longTradeSecurities.contains(sid),
            let last = lastClosingIndex[sid], index <= last else { continue }
          var average = averages[sid] ?? (shares: 0, actualShares: 0, cost: 0)
          let shares = try decimal(row.shares)
          guard shares > 0, let charges = try unitSum(row, types: ["FEE", "TAX"]) else {
            throw PortfolioCalculationError.unsupported("Durchschnittseinstand ist unvollständig.")
          }
          let amount = try decimal(row.amount)
          let rate = rates.rate(row.currency, currency, localDay(row.date))!
          let security = document.securities.first(where: { $0.id == sid })!
          let foreignGross: Decimal?
          if row.currency != currency && security.currency == currency,
            let grossUnit = row.units.first(where: { $0.type == "GROSS_VALUE" }),
            let forex = grossUnit.forexAmount
          {
            foreignGross = try decimal(forex)
          } else {
            foreignGross = nil
          }
          if ["BUY", "DELIVERY_INBOUND"].contains(row.type) {
            guard !(average.actualShares < 0 && average.actualShares + shares > 0) else {
              throw PortfolioCalculationError.unsupported(
                "Handelsrichtungswechsel innerhalb einer Buchung sind in der Zahlungsübersicht noch nicht unterstützt."
              )
            }
            average.shares += shares
            average.actualShares += shares
            if average.actualShares > 0 { historicalLongSecurities.insert(sid) }
            average.cost += foreignGross ?? halfDown((amount - charges) * rate, scale: 2)
          } else if ["SELL", "DELIVERY_OUTBOUND"].contains(row.type) {
            guard !(average.actualShares > 0 && average.actualShares - shares < 0) else {
              throw PortfolioCalculationError.unsupported(
                "Handelsrichtungswechsel innerhalb einer Buchung sind in der Zahlungsübersicht noch nicht unterstützt."
              )
            }
            if longClosingIds.contains(row.id) {
              let entry: Decimal
              if average.actualShares > 0 {
                let ratio =
                  asDouble(shares * 100_000_000) / asDouble(average.actualShares * 100_000_000)
                guard
                  let decimalRatio = Decimal(
                    string: String(ratio), locale: Locale(identifier: "en_US_POSIX"))
                else {
                  throw PortfolioCalculationError.unsupported(
                    "Durchschnittseinstand ist nicht darstellbar.")
                }
                entry = halfDown(average.cost * decimalRatio, scale: 2)
              } else {
                entry = 0
              }
              averageProfits[row.id] =
                (foreignGross ?? halfDown((amount + charges) * rate, scale: 2)) - entry
            }
            let openingShort = average.actualShares == 0 && shares > 0
            if openingShort
              && (historicalShortSecurities.contains(sid) || historicalLongSecurities.contains(sid))
            {
              throw PortfolioCalculationError.unsupported(
                "Mehrere Short-/Long-Phasen sind beim Durchschnittseinstand noch nicht unterstützt."
              )
            }
            average.actualShares -= shares
            if average.actualShares < 0 { historicalShortSecurities.insert(sid) }
            let remaining = average.shares - shares
            if remaining <= 0 || average.shares <= 0 {
              average.shares = 0
              average.cost = 0
            } else {
              let scaledHeldShares = asDouble(average.shares * 100_000_000)
              let cents = floor(
                asDouble(average.cost * 100) / scaledHeldShares
                  * asDouble(remaining * 100_000_000) + 0.5)
              guard cents.isFinite, abs(cents) <= 9_007_199_254_740_991 else {
                throw PortfolioCalculationError.unsupported(
                  "Durchschnittseinstand überschreitet die unterstützte Präzision.")
              }
              average.cost = Decimal(cents) / 100
              average.shares = remaining
            }
          }
          averages[sid] = average
        }
        if historicalShortSecurities.contains(where: {
          transferredSecurities.contains($0) || (securityOwners[$0]?.count ?? 0) > 1
        }) {
          throw PortfolioCalculationError.unsupported(
            "Durchschnittseinstand mit Short-Überträgen oder Shortpositionen in mehreren Depots ist noch nicht unterstützt."
          )
        }
        if !historicalShortSecurities.isEmpty {
          warnings.append(
            "PP-Durchschnittseinstand berücksichtigt auch frühere Short-Deckungskäufe; das Handelsergebnis kann vom wirtschaftlichen FIFO-Gewinn abweichen."
          )
        }
      }
      for trade in collection.trades {
        // PP deliberately omits short trades when moving-average cost is selected.
        if options.costMethod == "movingAverage" && !trade.isLong { continue }
        let value =
          options.costMethod == "movingAverage"
          ? trade.transactionIds.last.flatMap { averageProfits[$0].map(decimalString) }
          : trade.grossProfitLoss
        guard let value, let closing = trade.transactionIds.last else {
          throw PortfolioCalculationError.unsupported(
            "Brutto-Handelsergebnis kann nicht vollständig zugeordnet werden.")
        }
        let profit = try decimal(value)
        if profit != 0 {
          entries.append(
            PaymentEntry(
              vehicleId: trade.securityId, date: localDay(trade.end), amount: decimalString(profit),
              transactionId: closing))
        }
      }
    }
  }
  for transaction in transactions {
    let day = localDay(transaction.date)
    guard validDay(day) else { throw PortfolioCalculationError.invalidDate(transaction.date) }
    if day > options.date || options.from.map({ day <= $0 }) == true { continue }
    let type = transaction.type
    let value: Decimal?
    let vehicle: String
    if transaction.ownerType == "portfolio" {
      guard let sid = transaction.securityId else { continue }
      vehicle = sid
      switch mode {
      case .taxes: value = try unitSum(transaction, types: ["TAX"]).map { -$0 }
      case .fees: value = try unitSum(transaction, types: ["FEE"]).map { -$0 }
      case .all:
        value = try unitSum(transaction, types: ["FEE", "TAX"]).map { -$0 }
      case .saving:
        if type == "DELIVERY_INBOUND" {
          value = try decimal(transaction.amount)
        } else if type == "DELIVERY_OUTBOUND" {
          value = try -decimal(transaction.amount)
        } else {
          continue
        }
      default: continue
      }
    } else if transaction.ownerType == "account" {
      vehicle = transaction.securityId ?? transaction.ownerId
      let allowed: Set<String>
      switch mode {
      case .dividends: allowed = ["DIVIDENDS"]
      case .interest: allowed = ["INTEREST", "INTEREST_CHARGE"]
      case .earnings: allowed = ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"]
      case .taxes: allowed = ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "TAXES", "TAX_REFUND"]
      case .fees: allowed = ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND"]
      case .saving: allowed = ["DEPOSIT", "REMOVAL"]
      case .trades: continue
      case .all:
        allowed = [
          "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "TAXES", "TAX_REFUND", "FEES", "FEES_REFUND",
        ]
      }
      guard allowed.contains(type) else { continue }
      if mode == .taxes && !["TAXES", "TAX_REFUND"].contains(type) {
        value = try unitSum(transaction, types: ["TAX"]).map { -$0 }
      } else if mode == .fees && !["FEES", "FEES_REFUND"].contains(type) {
        value = try unitSum(transaction, types: ["FEE"]).map { -$0 }
      } else {
        let debit = ["INTEREST_CHARGE", "TAXES", "FEES", "REMOVAL"].contains(type)
        let amount = try decimal(transaction.amount)
        if gross && mode != .taxes && mode != .fees && mode != .all {
          value = try unitSum(transaction, types: ["FEE", "TAX"]).map {
            (amount + (debit ? -$0 : $0)) * (debit ? -1 : 1)
          }
        } else {
          value = amount * (debit ? -1 : 1)
        }
      }
    } else {
      continue
    }
    if value == 0 { continue }
    entries.append(
      PaymentEntry(
        vehicleId: vehicle, date: day, amount: converted(value, transaction, day),
        transactionId: transaction.id))
  }
  entries.sort {
    ($0.date, $0.vehicleId, $0.transactionId ?? "") < (
      $1.date, $1.vehicleId, $1.transactionId ?? ""
    )
  }
  return PaymentReport(
    currency: currency, entries: entries, warnings: Array(Set(warnings)).sorted())
}
