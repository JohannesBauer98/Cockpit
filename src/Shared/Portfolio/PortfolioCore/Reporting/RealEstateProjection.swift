
import Foundation

public struct RealEstateLoanCashFlow: Sendable, Equatable {
  public var interest: Decimal? = 0
  public var principal: Decimal? = 0
  public var constructionInterest: Decimal? = 0
  public var commitmentInterest: Decimal? = 0

  static let unavailable = Self(interest: nil, principal: nil, constructionInterest: nil, commitmentInterest: nil)
}

/// Monthly loan and construction figures use the whole property in its own currency.
public struct RealEstatePlanMonth: Sendable, Equatable, Identifiable {
  public let end: String
  public var id: String { end }
  public var interest: Decimal? = 0
  public var principal: Decimal? = 0
  public var constructionInterest: Decimal? = 0
  public var commitmentInterest: Decimal? = 0
  public var purchasePayments: Decimal? = 0
  package var scheduledPurchaseInstallments: Decimal?
  package var scheduledClosingCosts: Decimal?
  public var drawdowns: Decimal? = 0
  public var plannedDrawdowns: Decimal = 0
  public var debt: Decimal? = 0
  public var loanBalances: [UUID: Decimal] = [:]
  public var loanCashFlow: [UUID?: RealEstateLoanCashFlow] = [:]

}

public struct RealEstatePlanYear: Sendable, Identifiable {
  public let id: String
  public let months: [RealEstatePlanMonth]
  public var end: String { months.last?.end ?? id + "-12-31" }
  public var debt: Decimal? { months.last?.debt }
  public var interest: Decimal? { total(\.interest) }
  public var principal: Decimal? { total(\.principal) }
  public var constructionInterest: Decimal? { total(\.constructionInterest) }
  public var commitmentInterest: Decimal? { total(\.commitmentInterest) }
  public func total(_ key: KeyPath<RealEstatePlanMonth, Decimal?>) -> Decimal? {
    let values = months.compactMap { $0[keyPath: key] }
    return values.count == months.count ? values.reduce(0, +) : nil
  }
}

public struct RealEstateProjection: Sendable {
  static let maximumProjectionYears = 80
  public enum Issue: Hashable, Sendable {
    case constructionAfterHandover(String)
    case incompletePurchaseSchedule
    case debtBalance(UUID)
    case loanTerms(UUID)
    case refinancing(UUID, String)
    case insufficientFunding
    case brokenPaymentLink
  }

  public let months: [RealEstatePlanMonth]
  public let issues: [Issue]
  public let purchasePrice: Decimal?
  public let commitments: Decimal?

  public var years: [RealEstatePlanYear] {
    Dictionary(grouping: months) { String($0.end.prefix(4)) }.sorted { $0.key < $1.key }
      .map { RealEstatePlanYear(id: $0.key, months: $0.value) }
  }

  public init(property: RealEstateProperty, document: PortfolioDocument, at day: String,
    horizon: Int = 30, useActual: Bool = true
  ) {
    var calculator = EstateProjectionCalculator(property: property, document: document, day: day, useActual: useActual)
    self.months = calculator.run(horizon: horizon)
    self.issues = calculator.issues
    self.purchasePrice = calculator.acquisition?.number("amount")
    self.commitments = calculator.loans.isEmpty && !property.debtFree ? nil :
      calculator.loans.compactMap { $0.entry.number("amount") }.reduce(0, +)
  }
}

public extension RealEstateProperty {
  var acquisitionDate: String? {
    entries.filter { $0.kind == .acquisition }.sorted(by: estateDateOrder).first?.day
  }
}

public extension RealEstateEntry {
  var projectedFixedRateEnd: String? {
    if let explicit = values["fixedUntil"], estateDate(explicit) != nil { return explicit }
    return estateLoanPeriodEnd(from: day, years: number("fixedYears"))
  }
}

private struct EstateLoanProjection {
  let entry: RealEstateEntry
  var balance: Decimal?
  var drawn: Decimal = 0
  var missingTerms = false
}

private struct EstateProjectionCalculator {
  let property: RealEstateProperty
  let document: PortfolioDocument
  let day: String
  let useActual: Bool
  let entries: [RealEstateEntry]
  let acquisition: RealEstateEntry?
  let completion: String?
  let milestones: [RealEstateEntry]
  let confirmedMilestoneDraws: [RealEstateEntry]
  let firstDay: String?
  let events: [String: [RealEstateEntry]]
  var loans: [EstateLoanProjection]
  var issues: [RealEstateProjection.Issue] = []

  init(property: RealEstateProperty, document: PortfolioDocument, day: String, useActual: Bool) {
    self.property = property
    self.document = document
    self.day = day
    self.useActual = useActual
    let entries = property.entries.filter { estateDate($0.day) != nil }.sorted(by: estateDateOrder)
    self.entries = entries
    // A confirmed acquisition replaces the plan for its purchase economics.
    self.acquisition = entries.last { $0.kind == .acquisition && !$0.planned && $0.day <= day }
      ?? entries.first { $0.kind == .acquisition && $0.planned }
    self.completion = useActual ? property.handoverDay ?? property.plannedConstructionEnd : property.plannedConstructionEnd
    self.milestones = RealEstateEntry.planningMilestones(in: entries)
    self.loans = entries.filter { $0.kind == .loan }.map {
      .init(entry: $0, balance: ($0.planned || $0.tracksLoanFromStart) ? 0 : nil)
    }
    self.confirmedMilestoneDraws = useActual ? entries.filter { entry in
      entry.kind == .draw && !entry.planned && entry.day <= day && entry.values["milestoneID"] != nil
        && entry.hasCurrentLink(in: document, currency: property.currency)
        && entries.contains { $0.kind == .loan && $0.id == entry.relatedID && $0.day <= entry.day }
    } : []
    self.events = Dictionary(grouping: entries) { String($0.day.prefix(7)) }
    self.firstDay = [acquisition?.day, loans.first?.entry.day, milestones.first?.day].compactMap { $0 }.min()

  }

  mutating func run(horizon: Int) -> [RealEstatePlanMonth] {
    guard let first = firstDay, let start = estateDate(String(first.prefix(7)) + "-01") else { return [] }
    let startYear = Int(first.prefix(4)) ?? 0
    let visibleYear = Int(day.prefix(4)) ?? startYear
    let years = min(RealEstateProjection.maximumProjectionYears, max(1, max(0, visibleYear - startYear) + horizon))
    let months = years * 12 - (Int(first.dropFirst(5).prefix(2)) ?? 1) + 1
    if let completion {
      for item in milestones where item.day > completion { flag(.constructionAfterHandover(item.day)) }
    }
    var result: [RealEstatePlanMonth] = []
    for offset in 0..<months {
      if Task.isCancelled { break }
      guard let start = estateCalendar.date(byAdding: .month, value: offset, to: start),
        let next = estateCalendar.date(byAdding: .month, value: 1, to: start),
        let last = estateCalendar.date(byAdding: .day, value: -1, to: next) else { break }
      let begin = estateDay(start)
      let end = estateDay(last)
      if useActual && entries.contains(where: { $0.kind == .sale && !$0.planned && $0.day <= day && $0.day < begin }) { break }
      var row = RealEstatePlanMonth(end: end)
      projectPurchase(&row, from: begin)
      projectLoans(&row, from: begin, next: estateDay(next))
      result.append(row)
    }
    return result
  }

  mutating func flag(_ issue: RealEstateProjection.Issue) {
    if !issues.contains(issue) { issues.append(issue) }
  }

  mutating func projectPurchase(_ row: inout RealEstatePlanMonth, from begin: String) {
    guard let acquisition, let price = acquisition.number("amount") else { return }
    let method = acquisition.values["drawMethod"] ?? "milestones"
    var amount: Decimal? = 0
    var funded: Decimal = 0
    if method == "atCompletion", let completion {
      if (begin...row.end).contains(completion) { amount = price }
    } else if method == "linear", let completion {
      let count = max(1, estateMonths(from: acquisition.day, to: completion) + 1)
      let step = estateMonths(from: acquisition.day, to: row.end)
      if (0..<count).contains(step) {
        let rate = estateRound(price / Decimal(count))
        amount = step == count - 1 ? price - rate * Decimal(count - 1) : rate
      }
    } else if !milestones.isEmpty {
      let amounts = milestones.map { $0.installmentAmount(purchasePrice: price) }
      if amounts.contains(nil) || abs(amounts.compactMap { $0 }.reduce(0,+) - price) > 0.05 {
        flag(.incompletePurchaseSchedule)
      }
      let due = zip(milestones, amounts).filter { (begin...row.end).contains($0.0.day) }
      amount = due.contains(where: { $0.1 == nil }) ? nil : due.compactMap(\.1).reduce(0, +)
      for (milestone, dueAmount) in due {
        guard let dueAmount else { continue }
        let drawn = confirmedMilestoneDraws.filter {
          $0.day <= row.end && $0.values["milestoneID"] == milestone.id.uuidString
        }.compactMap { $0.number("amount") }.reduce(0, +)
        funded += min(dueAmount, drawn)
      }
    } else if (begin...row.end).contains(acquisition.day) {
      amount = price
      if completion.map({ $0 > row.end }) == true { flag(.incompletePurchaseSchedule) }
    }
    let fees = (begin...row.end).contains(acquisition.day) ? acquisition.number("fees") : 0
    row.scheduledPurchaseInstallments = amount
    row.scheduledClosingCosts = fees
    if let amount, let fees { row.purchasePayments = amount + fees }
    else { row.purchasePayments = nil }
    // A confirmed drawdown can fund a planned installment before its due month.
    row.drawdowns = amount.map { max(0, $0 - funded) }
  }

  mutating func projectLoans(_ row: inout RealEstatePlanMonth, from begin: String, next: String) {
    let purchaseDraw = row.drawdowns
    row.drawdowns = 0
    let monthEvents = events[String(begin.prefix(7)), default: []]
    let explicitDraws = entries.contains { $0.kind == .draw && $0.planned }
    let active = loans.indices.filter { loans[$0].entry.day <= row.end }
    let commitments = active.filter { loans[$0].entry.planned }.reduce(Decimal.zero) {
      $0 + (loans[$1].entry.number("amount") ?? 0)
    }
    if active.isEmpty {
      if !property.debtFree && loans.isEmpty {
        row.debt = nil
        if property.status == .owned {
          row.interest = nil
          row.principal = nil
        }
      }
      return
    }
    for index in active {
      let loan = loans[index].entry
      var cashFlow = RealEstateLoanCashFlow()
      defer { row.loanCashFlow[loan.id] = cashFlow }
      let movements = monthEvents.filter { $0.relatedID == loan.id && $0.kind.isDebtMovement &&
        ($0.planned || useActual && $0.day <= day) }
      let refinancing = entries.last { $0.kind == .refinance && $0.relatedID == loan.id &&
        $0.day <= row.end && ($0.planned || useActual && $0.day <= day) }
      let origin = refinancing ?? loan
      let cap = loan.number("amount") ?? 0
      var balance = loans[index].balance
      let recordedThrough = min(row.end, day)
      let recordedBalance = useActual ? property.confirmed(.balance, through: recordedThrough)
        .last { $0.relatedID == loan.id && $0.day >= begin } : nil
      if let recordedBalance {
        balance = property.balance(for: loan, at: recordedThrough, in: document)
        loans[index].drawn = property.remainingCredit(for: loan, through: recordedBalance.day, in: document)
          .map { cap - $0 } ?? cap
        if let startDrawn = property.confirmedDrawdowns(for: loan, through: recordedBalance.day, in: document),
          let endDrawn = property.confirmedDrawdowns(for: loan, through: recordedThrough, in: document) {
          loans[index].drawn += endDrawn - startDrawn
        }
        add(balance, to: &row.debt)
        row.loanBalances[loan.id] = balance
        row.interest = nil
        row.principal = nil
        cashFlow = .unavailable
        loans[index].balance = balance
        continue
      }
      if movements.contains(where: { !$0.planned && ($0.day < loan.day || ($0.number("amount") ?? -1) < 0 ||
        !$0.hasCurrentLink(in: document, currency: property.currency)) }) {
        flag(.brokenPaymentLink)
        loans[index].balance = nil
        row.debt = nil
        row.interest = nil
        row.principal = nil
        cashFlow = .unavailable
        continue
      }
      if balance == nil, !loans[index].missingTerms, useActual,
        movements.contains(where: { $0.kind == .draw && !$0.planned }),
        property.balance(for: loan, at: recordedThrough, in: document) != nil {
        balance = 0
      }
      guard let opening = balance else {
        row.debt = nil
        row.interest = nil
        row.principal = nil
        cashFlow = .unavailable
        if !loans[index].missingTerms && property.confirmed(.balance, through: day).last(where: { $0.relatedID == loan.id }) == nil {
          flag(.debtBalance(loan.id))
        }
        continue
      }
      let draws = movements.filter { $0.kind == .draw }
      let draw = draws.compactMap { $0.number("amount") }.reduce(0, +)
      let confirmedDraw = draws.filter { !$0.planned }.compactMap { $0.number("amount") }.reduce(0, +)
      var plannedDraw: Decimal = draw
      if loan.planned, usesPurchaseDraws, !explicitDraws, draw == 0, commitments > 0, let purchaseDraw {
        plannedDraw = min(max(0,cap-loans[index].drawn), estateRound(purchaseDraw * cap / commitments))
      }
      loans[index].drawn += plannedDraw
      add(plannedDraw, to: &row.drawdowns)
      row.plannedDrawdowns += plannedDraw - confirmedDraw
      let maturity = estateLoanPeriodEnd(from: origin.day, years: origin.number("years"))
      let closing = [origin.projectedFixedRateEnd, maturity].compactMap { $0 }.min()
      let construction = (completion.map { row.end <= $0 || begin < $0 } ?? false) &&
        (loan.planned || loan.tracksLoanFromStart)
      // A maturity or fixed-rate boundary is a gap until dated terms or
      // an explicit payoff are present. Never carry last month's rate.
      let payoff = movements.first { $0.kind == .payoff }
      let ends = closing.map { $0 < row.end } ?? false
      if ends, let closing, (opening > 0 || plannedDraw > 0), payoff == nil {
        flag(.refinancing(loan.id, closing))
        loans[index].missingTerms = true
        row.debt = nil
        row.interest = nil
        row.principal = nil
        cashFlow = .unavailable
        loans[index].balance = nil
        continue
      }
      if let payoff, let amount = payoff.number("amount"), amount >= opening + plannedDraw {
        let principal = min(amount, opening + plannedDraw)
        let interest = (payoff.number("interest") ?? 0) + (payoff.number("fees") ?? 0)
        add(principal, to: &row.principal)
        add(interest, to: &row.interest)
        cashFlow.principal = principal
        cashFlow.interest = interest
        loans[index].balance = 0
        row.loanBalances[loan.id] = 0
        continue
      }
      let rate = origin.number("rate")
      let plannedAfterDraw = opening + plannedDraw
      if plannedAfterDraw > 0 && rate == nil { flag(.loanTerms(loan.id)) }
      let dailyWeight: Decimal
      if draw > 0 {
        let window = Decimal(max(1, estateDays(from: begin, to: next)))
        dailyWeight = movements.filter { $0.kind == .draw }.reduce(0) {
          $0 + ($1.number("amount") ?? 0) * Decimal(estateDays(from: $1.day, to: next)) / window
        }
      } else {
        dailyWeight = plannedDraw
      }
      let interest = rate.map { estateRound((opening + dailyWeight) * $0 / 1200) } ?? (plannedAfterDraw == 0 ? 0 : nil)
      if construction {
        add(interest, to: &row.constructionInterest)
        cashFlow.constructionInterest = interest
      } else {
        add(interest, to: &row.interest)
        cashFlow.interest = interest
      }
      if let free = loan.number("commitmentFreeMonths"), estateMonths(from: loan.day, to: begin) >= NSDecimalNumber(decimal: free).intValue,
        loans[index].drawn < cap, loan.planned {
        let commitment = loan.number("commitmentRate").map { estateRound((cap - loans[index].drawn)*$0/100) }
        add(commitment, to: &row.commitmentInterest)
        cashFlow.commitmentInterest = commitment
      }
      let payments = movements.filter { $0.kind == .payment || $0.kind == .payoff }
      var principal = payments.compactMap { $0.number("amount") }.reduce(Decimal.zero,+)
      if !payments.isEmpty {
        let bookedInterest = payments.reduce(Decimal.zero) { $0 + ($1.number("interest") ?? 0) + ($1.number("fees") ?? 0) }
        if construction, let interest {
          row.constructionInterest? += bookedInterest - interest
          cashFlow.constructionInterest = bookedInterest
        }
        if !construction, let interest {
          row.interest? += bookedInterest - interest
          cashFlow.interest = bookedInterest
        }
      }
      let repaymentStart = origin.values["repaymentStart"] ?? max(origin.day, completion ?? origin.day)
      let grace = NSDecimalNumber(decimal: (origin.number("interestOnly") ?? 0)*12).intValue
      if payments.isEmpty && !construction && estateMonths(from: repaymentStart, to: begin) >= grace && plannedAfterDraw > 0 {
        let repayment = origin.scheduledLoanPayment(commitment: origin.number("amount") ?? cap, interestRate: rate)
        if let repayment, let interest, repayment >= interest { principal = min(plannedAfterDraw, repayment - interest) }
        else {
          row.principal = nil
          cashFlow.principal = nil
          row.debt = nil
          loans[index].balance = nil
          flag(.loanTerms(loan.id))
          loans[index].missingTerms = true
          continue
        }
      }
      let after = opening + plannedDraw - principal
      loans[index].balance = after >= 0 ? after : nil
      cashFlow.principal = after >= 0 ? principal : nil
      add(cashFlow.principal, to: &row.principal)
      row.loanBalances[loan.id] = loans[index].balance
      add(loans[index].balance, to: &row.debt)
    }
    if commitments > 0, let purchaseDraw, purchaseDraw > commitments - loans.reduce(0, { $0 + $1.drawn }) + (row.drawdowns ?? 0) {
      flag(.insufficientFunding)
    }
  }

  var usesPurchaseDraws: Bool { acquisition != nil }
}

let estateCalendar: Calendar = {
  var result = Calendar(identifier: .gregorian)
  result.timeZone = TimeZone(secondsFromGMT: 0)!
  return result
}()

func estateDate(_ text: String) -> Date? {
  let parts = text.split(separator: "-").compactMap { Int($0) }
  guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]),
    (1...31).contains(parts[2]), let date = estateCalendar.date(from:
      DateComponents(year: parts[0], month: parts[1], day: parts[2])), estateDay(date) == text else { return nil }
  return date
}

func estateDay(_ date: Date) -> String {
  let p = estateCalendar.dateComponents([.year,.month,.day], from: date)
  return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
}

extension RealEstateEntry {
  package func scheduledLoanPayment(commitment: Decimal?, interestRate: Decimal?) -> Decimal? {
    if let monthly = number("monthly") { return monthly }
    guard let commitment, let interestRate, let initial = number("initial") else { return nil }
    return estateRound(commitment * (interestRate + initial) / 1200)
  }
}

private func estateLoanPeriodEnd(from day: String, years: Decimal?) -> String? {
  guard let years, years > 0 && years <= 80, let start = estateDate(day),
    let end = estateCalendar.date(byAdding: .month, value: NSDecimalNumber(decimal: years*12).intValue, to: start),
    let last = estateCalendar.date(byAdding: .day, value: -1, to: end)
  else { return nil }
  return estateDay(last)
}

func estateNextDay(_ text: String) -> String? {
  estateDate(text).flatMap { estateCalendar.date(byAdding: .day, value: 1, to: $0) }.map(estateDay)
}

private func estateMonths(from start: String, to end: String) -> Int {
  guard let lhs = estateDate(String(start.prefix(7)) + "-01"),
    let rhs = estateDate(String(end.prefix(7)) + "-01") else { return 0 }
  return estateCalendar.dateComponents([.month], from: lhs, to: rhs).month ?? 0
}

func estateDays(from start: String, to end: String) -> Int {
  guard let left = estateDate(start), let right = estateDate(end) else { return 0 }
  return estateCalendar.dateComponents([.day], from: left, to: right).day ?? 0
}

private func estateDateOrder(_ a: RealEstateEntry, _ b: RealEstateEntry) -> Bool {
  (a.day,a.id.uuidString) < (b.day,b.id.uuidString)
}

func estateRound(_ value: Decimal) -> Decimal {
  var input = value
  var result = Decimal.zero
  NSDecimalRound(&result, &input, 2, .plain)
  return result
}

private func add(_ value: Decimal?, to target: inout Decimal?) {
  guard let existing = target, let value else { target = nil; return }
  target = existing + value
}
