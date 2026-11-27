import Foundation

public struct PlanGeneration: Sendable, Equatable {
  public var dates: [String]
  public var transactions: [Transaction]
  public var planTransactionIds: [String]
}

package struct PlanMonth: Hashable, Sendable, Identifiable {
  package let id: String
  package let scheduledDate: String
  package let isBooked: Bool
}

private struct PlanOccurrence: Equatable {
  let nominalDate: String
  let scheduledDate: String

  var month: String { String(nominalDate.prefix(7)) }

  init(_ nominalDate: String, calendar: String) throws {
    self.nominalDate = nominalDate
    scheduledDate = try adjusted(nominalDate, calendar)
  }
}

private func shift(_ day: String, _ n: Int) -> String {
  dayString(utcCalendar().date(byAdding: .day, value: n, to: parseDay(day)!)!)
}
private func month(_ day: String, _ offset: Int, _ preferred: Int) -> String {
  let c = utcCalendar()
  let d = c.dateComponents([.year, .month], from: parseDay(day)!)
  let total = d.year! * 12 + d.month! - 1 + offset
  let y = total / 12
  let m = total % 12 + 1
  let first = c.date(from: DateComponents(year: y, month: m, day: 1))!
  let last = c.range(of: .day, in: .month, for: first)!.count
  return dayString(c.date(from: DateComponents(year: y, month: m, day: min(preferred, last)))!)
}
private func adjusted(_ day: String, _ calendar: String) throws -> String {
  var d = day
  while try isMarketHoliday(d, calendar: calendar) { d = shift(d, 1) }
  return d
}
private func nextPlanAnchor(_ plan: InvestmentPlan, after last: String) -> String {
  let start = localDay(plan.start)
  let anchor = Int(start.suffix(2))!
  let lastDay = Int(last.suffix(2))!
  var previous = last
  var next: String
  if plan.interval < 100 {
    if lastDay != anchor {
      var best = Double.infinity
      for offset in [-1, 0, 1] {
        let candidate = month(last, offset, anchor)
        let distance = abs(parseDay(candidate)!.timeIntervalSince(parseDay(last)!))
        if distance < best {
          best = distance
          previous = candidate
        }
      }
    }
    next = month(previous, plan.interval, anchor)
  } else {
    func weekday(_ d: String) -> Int {
      let n = utcCalendar().component(.weekday, from: parseDay(d)!)
      return n == 1 ? 7 : n - 1
    }
    let offset = weekday(last) - weekday(start)
    if offset != 0 { previous = shift(last, -(offset > 0 ? offset : offset + 7)) }
    next = shift(previous, 7 * (plan.interval - 100))
  }
  return max(next, start)
}

private struct PlanSchedule {
  let plan: InvestmentPlan
  let calendar: String
  let first: PlanOccurrence
  let bookedMonths: Set<String>

  init(_ plan: InvestmentPlan, transactions: [Transaction], calendar: String) throws {
    self.plan = plan
    self.calendar = calendar
    let start = localDay(plan.start)
    guard validDay(start) else { throw PortfolioCalculationError.invalidDate(start) }
    guard (1..<200).contains(plan.interval), plan.interval != 100 else {
      throw PortfolioCalculationError.unsupported("Sparplan: ungültiges Intervall.")
    }
    var byId: [String: Transaction] = [:]
    for transaction in transactions {
      guard !transaction.id.isEmpty, byId.updateValue(transaction, forKey: transaction.id) == nil else {
        throw PortfolioCalculationError.unsupported("Doppelte oder fehlende Buchungs-ID.")
      }
    }
    let manual = plan.interval < 100 ? plan.manuallyBookedMonths ?? [:] : [:]
    var latest: String?
    var booked: Set<String> = []
    for id in plan.transactionIds {
      guard let transaction = byId[id] else {
        throw PortfolioCalculationError.unsupported("Sparplan: eine zuvor erzeugte Buchung fehlt.")
      }
      let day = localDay(transaction.date)
      guard validDay(day) else { throw PortfolioCalculationError.invalidDate(transaction.date) }
      if let month = manual[id] {
        booked.insert(month)
      } else if latest.map({ $0 < day }) ?? true {
        latest = day
      }
    }
    // A manual posting settles its month without moving the ordinary schedule's cursor.
    bookedMonths = booked
    first = try PlanOccurrence(latest.map { nextPlanAnchor(plan, after: $0) } ?? start, calendar: calendar)
  }

  func next(after occurrence: PlanOccurrence) throws -> PlanOccurrence {
    let next = try PlanOccurrence(nextPlanAnchor(plan, after: occurrence.scheduledDate), calendar: calendar)
    guard next.scheduledDate > occurrence.scheduledDate else {
      throw PortfolioCalculationError.unsupported(
        "Sparplan: Intervall erzeugt kein späteres Datum.")
    }
    return next
  }

  func firstOpen() throws -> PlanOccurrence {
    var current = first
    while bookedMonths.contains(current.month) { current = try next(after: current) }
    return current
  }

  func occurrences(through until: String) throws -> [PlanOccurrence] {
    guard validDay(until) else { throw PortfolioCalculationError.invalidDate(until) }
    var current = first
    var result: [PlanOccurrence] = []
    while current.scheduledDate <= until {
      result.append(current)
      guard result.count <= 10000 else {
        throw PortfolioCalculationError.unsupported("Sparplan: zu viele fällige Buchungen.")
      }
      current = try next(after: current)
    }
    return result
  }
}

public func schedulePlan(
  _ plan: InvestmentPlan, transactions: [Transaction], until: String, calendar: String = "default"
) throws -> [String] {
  let schedule = try PlanSchedule(plan, transactions: transactions, calendar: calendar)
  return try schedule.occurrences(through: until)
    .filter { !schedule.bookedMonths.contains($0.month) }.map(\.scheduledDate)
}

package func investmentPlanCalendar(_ plan: InvestmentPlan, in document: PortfolioDocument) -> String {
  let calendar = document.securities.first { $0.id == plan.securityId }?.calendar
  return calendar.flatMap { $0.isEmpty ? nil : $0 } ?? "default"
}

package func nextOpenPlanDate(_ plan: InvestmentPlan, in document: PortfolioDocument) throws -> String {
  try PlanSchedule(plan, transactions: document.transactions,
    calendar: investmentPlanCalendar(plan, in: document)).firstOpen().scheduledDate
}

package func planMonthChoices(
  _ plan: InvestmentPlan, in document: PortfolioDocument, through: String
) throws -> [PlanMonth] {
  guard (1..<100).contains(plan.interval) else { return [] }
  let schedule = try PlanSchedule(plan, transactions: document.transactions,
    calendar: investmentPlanCalendar(plan, in: document))
  let limit = max(through, try schedule.firstOpen().scheduledDate)
  return try schedule.occurrences(through: limit).map {
    PlanMonth(id: $0.month, scheduledDate: $0.scheduledDate, isBooked: schedule.bookedMonths.contains($0.month))
  }
}

package func bookPlanMonth(
  _ selection: PlanMonth, planId: String, bookingDate: String,
  in document: inout PortfolioDocument, allocateId: () -> String
) throws {
  try validateIdentifiers(document)
  guard let index = document.plans.firstIndex(where: { $0.id == planId }) else {
    throw PortfolioCalculationError.unsupported("The investment plan is missing.")
  }
  let plan = document.plans[index]
  guard !selection.isBooked, try planMonthChoices(plan, in: document, through: selection.scheduledDate)
    .contains(selection) else {
    throw PortfolioCalculationError.unsupported("The selected investment plan month is no longer open.")
  }
  guard validDay(bookingDate) else { throw PortfolioCalculationError.invalidDate(bookingDate) }
  let result = try makePlanTransactions(document, plan: plan, dates: [bookingDate], allocateId: allocateId)
  guard let id = result.planTransactionIds.last else {
    throw PortfolioCalculationError.unsupported("The investment plan transaction could not be created.")
  }
  var months = plan.manuallyBookedMonths ?? [:]
  months[id] = selection.id
  document.transactions += result.transactions
  document.plans[index].transactionIds = result.planTransactionIds
  document.plans[index].manuallyBookedMonths = months
}

package func canExportPlanSchedule(_ plan: InvestmentPlan, in document: PortfolioDocument) throws -> Bool {
  guard plan.interval < 100, let months = plan.manuallyBookedMonths, !months.isEmpty else { return true }
  let calendar = investmentPlanCalendar(plan, in: document)
  let next = try PlanSchedule(plan, transactions: document.transactions, calendar: calendar).firstOpen()
  guard months.values.allSatisfy({ $0 < next.month }) else { return false }
  var conventional = plan
  conventional.manuallyBookedMonths = nil
  return try PlanSchedule(conventional, transactions: document.transactions, calendar: calendar).first == next
}
public func generatePlanTransactions(
  _ doc: PortfolioDocument, planId: String, until: String, allocateId: () -> String
) throws -> PlanGeneration {
  try validateIdentifiers(doc)
  guard let plan = doc.plans.first(where: { $0.id == planId }) else {
    throw PortfolioCalculationError.unsupported("Sparplan nicht gefunden.")
  }
  let dates = try schedulePlan(
    plan, transactions: doc.transactions, until: until, calendar: investmentPlanCalendar(plan, in: doc))
  return try makePlanTransactions(doc, plan: plan, dates: dates, allocateId: allocateId)
}

private func makePlanTransactions(
  _ doc: PortfolioDocument, plan: InvestmentPlan, dates: [String], allocateId: () -> String
) throws -> PlanGeneration {
  if dates.isEmpty {
    return PlanGeneration(dates: [], transactions: [], planTransactionIds: plan.transactionIds)
  }
  let security = doc.securities.first { $0.id == plan.securityId }
  let portfolio = doc.portfolios.first { $0.id == plan.portfolioId }
  let account = doc.accounts.first { $0.id == plan.accountId }
  let reference = doc.accounts.first { $0.id == portfolio?.referenceAccountId }
  guard let currency = account?.currency ?? reference?.currency else {
    throw PortfolioCalculationError.unsupported("Sparplan: Verrechnungskonto oder Währung fehlt.")
  }
  let amount = try decimal(plan.amount)
  let fees = try decimal(plan.fees)
  let taxes = try decimal(plan.taxes)
  guard [amount, fees, taxes].allSatisfy({ $0 >= 0 && rounded($0, scale: 2) == $0 }) else {
    throw PortfolioCalculationError.unsupported(
      "Sparplan: Betrag, Gebühren und Steuern müssen auf Cent genau und nicht negativ sein.")
  }
  let rates = try RateBook(doc.exchangeRates ?? [])
  let existing = Set(doc.transactions.map(\.id))
  var allocated: Set<String> = []
  var result: [Transaction] = []
  var planIds = plan.transactionIds
  func newId() throws -> String {
    let id = allocateId()
    guard !id.isEmpty, !existing.contains(id), !allocated.contains(id) else {
      throw PortfolioCalculationError.unsupported("Sparplan: doppelte Buchungs-ID.")
    }
    allocated.insert(id)
    return id
  }
  for day in dates {
    let date = day + "T00:00"
    let note = "Sparplan: " + plan.name
    if plan.type == "PURCHASE_OR_DELIVERY" {
      guard let p = portfolio, let s = security else {
        throw PortfolioCalculationError.unsupported("Sparplan: Depot oder Wertpapier fehlt.")
      }
      guard let price = quote(s, day) else {
        throw PortfolioCalculationError.unsupported("Sparplan: Kurs für \(s.name) am \(day) fehlt.")
      }
      guard validDay(price.date) else { throw PortfolioCalculationError.invalidDate(price.date) }
      let priceValue = try decimal(price.value)
      guard priceValue > 0 else {
        throw PortfolioCalculationError.unsupported("Sparplan: Kurs ist nicht positiv.")
      }
      var available = amount - fees - taxes
      guard available >= 0 else {
        throw PortfolioCalculationError.unsupported(
          "Sparplan: Gebühren und Steuern übersteigen den Betrag.")
      }
      var units: [TransactionUnit] = []
      if fees != 0 {
        units.append(TransactionUnit(type: "FEE", amount: decimalString(fees), currency: currency))
      }
      if taxes != 0 {
        units.append(TransactionUnit(type: "TAX", amount: decimalString(taxes), currency: currency))
      }
      if currency != s.currency {
        guard let forward = rates.rate(currency, s.currency, day),
          let back = rates.rate(s.currency, currency, day)
        else {
          throw PortfolioCalculationError.unsupported(
            "Sparplan: Wechselkurs \(currency)/\(s.currency) am \(day) fehlt.")
        }
        let forex = halfDown(available * forward, scale: 2)
        units.append(
          TransactionUnit(
            type: "GROSS_VALUE", amount: decimalString(available), currency: currency,
            forexAmount: decimalString(forex), forexCurrency: s.currency,
            exchangeRate: decimalString(back)))
        available = forex
      }
      // PP uses a Double for this scaled calculation and Math.round on
      // the resulting number of 10^-8 shares, so exact Decimal division
      // can differ by one or more units at floating-point boundaries.
      let scaledMoney = asDouble(available * 100)
      let scaledPrice = asDouble(priceValue * 100_000_000)
      let rawShares = scaledMoney * 100_000_000 * 1_000_000 / scaledPrice
      guard rawShares.isFinite, rawShares >= 0,
        let integerShares = Int64(exactly: rawShares.rounded(.toNearestOrAwayFromZero))
      else {
        throw PortfolioCalculationError.unsupported(
          "Sparplan: Stückzahl überschreitet den unterstützten Wertebereich.")
      }
      let shares = Decimal(integerShares) / 100_000_000
      let id = try newId()
      let group = account == nil ? nil : try newId()
      let transaction = Transaction(
        id: id, ownerType: "portfolio", ownerId: p.id,
        type: account == nil ? "DELIVERY_INBOUND" : "BUY", date: date,
        amount: decimalString(amount), currency: currency, shares: decimalString(shares),
        securityId: s.id, note: note, crossEntryId: group, units: units)
      result.append(transaction)
      planIds.append(id)
      if let a = account {
        var peer = transaction
        peer.id = try newId()
        peer.ownerType = "account"
        peer.ownerId = a.id
        peer.shares = "0"
        peer.units = []
        result.append(peer)
      }
    } else {
      guard let a = account, let type = plan.type,
        ["DEPOSIT", "REMOVAL", "INTEREST"].contains(type)
      else {
        throw PortfolioCalculationError.unsupported("Sparplan: Konto oder Buchungsart ungültig.")
      }
      let id = try newId()
      let units =
        taxes == 0
        ? [] : [TransactionUnit(type: "TAX", amount: decimalString(taxes), currency: currency)]
      result.append(
        Transaction(
          id: id, ownerType: "account", ownerId: a.id, type: type, date: date,
          amount: decimalString(amount), currency: currency, shares: "0", note: note, units: units))
      planIds.append(id)
    }
  }
  return PlanGeneration(dates: dates, transactions: result, planTransactionIds: planIds)
}
