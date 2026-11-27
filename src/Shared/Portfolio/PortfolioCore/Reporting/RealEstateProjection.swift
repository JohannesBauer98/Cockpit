
import Foundation

public struct RealEstateLoanCashFlow: Sendable, Equatable {
  public var interest: Decimal? = 0
  public var principal: Decimal? = 0
  public var constructionInterest: Decimal? = 0
  public var commitmentInterest: Decimal? = 0

  static let unavailable = Self(interest: nil, principal: nil, constructionInterest: nil, commitmentInterest: nil)
}

/// Monthly figures use the whole property in its own currency. A missing value
/// propagates to reports that depend on it.
public struct RealEstatePlanMonth: Sendable, Equatable, Identifiable {
  public let end: String
  public var id: String { end }
  public var rent: Decimal = 0
  public var grossRent: Decimal?
  public var vacancyLoss: Decimal?
  public var operatingCostRecoveries: Decimal?
  public var operatingCosts: Decimal = 0
  public var reserves: Decimal = 0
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
  public var value: Decimal?
  public var scheduledCapital: Decimal = 0
  public var capitalByDay: [String: Decimal] = [:]
  public var taxableIncome: Decimal?
  public var taxableOperatingCosts: Decimal?
  public var estimatedTaxForYear: Decimal?
  public var depreciation: Decimal?
  public var taxPayment: Decimal?
  public var isRecorded = false
  public var hasUnavailableBookings = false

  public var equity: Decimal? { estateDifference(value, debt) }
  public var operatingCash: Decimal? {
    guard let interest, let principal, let constructionInterest, let commitmentInterest else { return nil }
    return rent - operatingCosts - reserves - interest - principal - constructionInterest - commitmentInterest
  }
  public var cashAfterTax: Decimal? {
    guard let operatingCash, let taxPayment else { return nil }
    return operatingCash + taxPayment
  }
  public var liquidity: Decimal? {
    guard let operatingCash, let purchasePayments, let drawdowns else { return nil }
    return operatingCash - purchasePayments + drawdowns
  }
}

public struct RealEstateRentAssumptions: Sendable {
  public let monthlyRent: Decimal
  public let vacancy: Decimal
  public let annualOwnerCosts: Decimal
  public let annualReserves: Decimal

  public init(_ entry: RealEstateEntry) {
    monthlyRent = (entry.number("amount") ?? 0) + (entry.number("parking") ?? 0)
    let vacancy = min(1, max(0, (entry.number("vacancy") ?? 0) / 100))
    self.vacancy = vacancy
    annualOwnerCosts = (entry.number("operatingAnnual") ?? 0) + (entry.number("recoverableAnnual") ?? 0) * vacancy
    annualReserves = entry.number("reservesAnnual") ?? 0
  }

  public var effectiveMonthlyRent: Decimal { monthlyRent * (1 - vacancy) }
  public var annualEffectiveRent: Decimal { estateRound(effectiveMonthlyRent) * 12 }
}

public struct RealEstatePlanYear: Sendable, Identifiable {
  public let id: String
  public let months: [RealEstatePlanMonth]
  public var end: String { months.last?.end ?? id + "-12-31" }
  public var debt: Decimal? { months.last?.debt }
  public var value: Decimal? { months.last?.value }
  public var equity: Decimal? { months.last?.equity }
  public var rent: Decimal { months.reduce(0) { $0 + $1.rent } }
  public var operatingCosts: Decimal { months.reduce(0) { $0 + $1.operatingCosts } }
  public var reserves: Decimal { months.reduce(0) { $0 + $1.reserves } }
  public var interest: Decimal? { total(\.interest) }
  public var principal: Decimal? { total(\.principal) }
  public var constructionInterest: Decimal? { total(\.constructionInterest) }
  public var commitmentInterest: Decimal? { total(\.commitmentInterest) }
  public var cashFlow: Decimal? { total(\.operatingCash) }
  public var liquidity: Decimal? { total(\.liquidity) }
  public var depreciation: Decimal? { total(\.depreciation) }
  public var taxableIncome: Decimal? { total(\.taxableIncome) }
  public var taxableOperatingCosts: Decimal? { total(\.taxableOperatingCosts) }
  public var estimatedTaxForYear: Decimal? { months.last?.estimatedTaxForYear }
  public var scheduledCapital: Decimal { months.reduce(0) { $0 + $1.scheduledCapital } }
  public var tax: Decimal? { total(\.taxPayment) }
  public var cashAfterTax: Decimal? {
    guard let cashFlow, let tax else { return nil }
    return cashFlow + tax
  }

  public func total(_ key: KeyPath<RealEstatePlanMonth, Decimal?>) -> Decimal? {
    let values = months.compactMap { $0[keyPath: key] }
    return values.count == months.count ? values.reduce(0, +) : nil
  }
}

public struct RealEstatePlanningBaseline: Codable, Equatable, Sendable {
  public let approvedOn: String
  public let months: [String: [String: String]]

  public init(approvedOn: String, plan: RealEstateProjection) {
    self.approvedOn = approvedOn
    self.months = Dictionary(uniqueKeysWithValues: plan.months.map { month in
      (month.end, RealEstatePlanActual.categories.reduce(into: [:]) { result, category in
        if let value = category.planned(month) {
          result[category.rawValue] = NSDecimalNumber(decimal: value).stringValue
        }
      })
    })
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
    case unreviewedTax
    case brokenPaymentLink
  }

  public let months: [RealEstatePlanMonth]
  public let issues: [Issue]
  public let purchasePrice: Decimal?
  public let closingCosts: Decimal?
  public let commitments: Decimal?
  public let initialCapital: Decimal?
  public let cashBuffer: Decimal

  public var investment: Decimal? {
    guard let purchasePrice, let closingCosts else { return nil }
    return purchasePrice + closingCosts
  }
  public var purchaseFundingBuffer: Decimal? {
    guard let initialCapital, let commitments, let investment else { return nil }
    return initialCapital + commitments - investment
  }
  public var years: [RealEstatePlanYear] {
    Dictionary(grouping: months) { String($0.end.prefix(4)) }.sorted { $0.key < $1.key }
      .map { RealEstatePlanYear(id: $0.key, months: $0.value) }
  }

  public init(property: RealEstateProperty, document: PortfolioDocument, at day: String,
    horizon: Int = 30, useActual: Bool = true, drawMethod: String? = nil,
    refinancingRate: Decimal? = nil, marketGrowth: Decimal? = nil,
    includesActivityHistory: Bool = false
  ) {
    var calculator = EstateProjectionCalculator(property: property, document: document, day: day,
      useActual: useActual, drawMethod: drawMethod, refinancingRate: refinancingRate, marketGrowth: marketGrowth,
      includesActivityHistory: includesActivityHistory)
    self.months = calculator.run(horizon: horizon)
    self.issues = calculator.issues
    self.purchasePrice = calculator.acquisition?.number("amount")
    self.closingCosts = calculator.acquisition?.number("fees")
    self.commitments = calculator.loans.isEmpty && !property.debtFree ? nil :
      calculator.loans.compactMap { $0.entry.number("amount") }.reduce(0, +)
    self.initialCapital = calculator.initialCapital
    self.cashBuffer = calculator.capital.first { $0.number("cashBuffer") != nil }?.number("cashBuffer") ?? 0
  }

  static func recordedYears(property: RealEstateProperty, document: PortfolioDocument, through day: String) -> [RealEstatePlanYear] {
    var calculator = EstateProjectionCalculator(property: property, document: document, day: day, useActual: true,
      drawMethod: nil, refinancingRate: nil, marketGrowth: nil, includesActivityHistory: true)
    return calculator.runRecorded()
  }
}

public extension RealEstateProperty {
  var usesNativePlanning: Bool {
    entries.contains { [.acquisition, .rentPlan, .capital, .tax, .scenario].contains($0.kind) &&
      !($0.kind == .scenario && $0.values["amount"] != nil && $0.values["growth"] == nil) }
  }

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
  let includesActivityHistory: Bool
  let drawMethod: String?
  let refinancingRate: Decimal?
  let marketGrowth: Decimal?
  let entries: [RealEstateEntry]
  let acquisition: RealEstateEntry?
  let completion: String?
  let rentPlans: [RealEstateEntry]
  let milestones: [RealEstateEntry]
  let confirmedMilestoneDraws: [RealEstateEntry]
  let capital: [RealEstateEntry]
  let firstDay: String?
  var initialCapital: Decimal? {
    guard !capital.isEmpty, let firstDay else { return nil }
    return capital.filter { $0.day <= firstDay && $0.values["direction"] != "refund" }
      .compactMap { $0.number("amount") }.reduce(0,+)
  }
  let tax: RealEstateEntry?
  let events: [String: [RealEstateEntry]]
  var loans: [EstateLoanProjection]
  var issues: [RealEstateProjection.Issue] = []
  var deferredTax: [String: Decimal] = [:]
  var taxBase: Decimal = 0
  var incompleteTaxBase = false
  var remainingDepreciation: Decimal?
  var referenceYearBasis: Decimal?
  var remainingParking: Decimal?
  var remainingSpecial: Decimal?

  init(property: RealEstateProperty, document: PortfolioDocument, day: String,
    useActual: Bool, drawMethod: String?, refinancingRate: Decimal?, marketGrowth: Decimal?,
    includesActivityHistory: Bool
  ) {
    self.property = property
    self.document = document
    self.day = day
    self.useActual = useActual
    self.includesActivityHistory = includesActivityHistory
    self.drawMethod = drawMethod
    self.refinancingRate = refinancingRate
    self.marketGrowth = marketGrowth
    let entries = property.entries.filter { estateDate($0.day) != nil }.sorted(by: estateDateOrder)
    self.entries = entries
    // A confirmed acquisition replaces the plan for its purchase economics.
    self.acquisition = entries.last { $0.kind == .acquisition && !$0.planned && $0.day <= day }
      ?? entries.first { $0.kind == .acquisition && $0.planned }
    self.completion = useActual ? property.handoverDay ?? property.plannedConstructionEnd : property.plannedConstructionEnd
    self.rentPlans = entries.filter { $0.kind == .rentPlan }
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
    self.capital = entries.filter { $0.kind == .capital && ($0.planned || useActual && $0.day <= day) }
    self.tax = entries.last { $0.kind == .tax && $0.day <= day && $0.values["taxReviewed"] == "yes" }
    let activityStart = includesActivityHistory ? entries.first {
      $0.kind == .lease ||
        (useActual && !$0.planned && $0.day <= day && ($0.kind.isOperatingCashFlow || $0.kind == .reserve))
    }?.day : nil
    self.firstDay = [acquisition?.day, rentPlans.first?.day, loans.first?.entry.day,
      milestones.first?.day, tax?.day, activityStart].compactMap { $0 }.min() ?? capital.first?.day
    self.remainingDepreciation = tax?.number("depreciationBasis")
    self.remainingParking = tax?.number("parkingBasis")
    self.remainingSpecial = tax?.number("specialBasis")
  }

  mutating func run(horizon: Int) -> [RealEstatePlanMonth] {
    guard let first = [firstDay, capital.first?.day].compactMap({ $0 }).min(), let start = estateDate(String(first.prefix(7)) + "-01") else { return [] }
    let startYear = Int(first.prefix(4)) ?? 0
    let visibleYear = Int(day.prefix(4)) ?? startYear
    let years = min(RealEstateProjection.maximumProjectionYears, max(1, max(0, visibleYear - startYear) + horizon))
    let months = years * 12 - (Int(first.dropFirst(5).prefix(2)) ?? 1) + 1
    if tax == nil { flag(.unreviewedTax) }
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
      for item in events[String(begin.prefix(7)), default: []] where
        item.kind == .capital && (item.planned || useActual && item.day <= day) {
        if let amount = item.number("amount") {
          let value = item.values["direction"] == "refund" ? -amount : amount
          row.capitalByDay[item.day, default: 0] += value
          row.scheduledCapital += value
        }
      }
      projectRent(&row, from: begin)
      let recorded = useActual && end <= day && (property.planningClosedThrough.map { end <= $0 } ?? false)
      projectPurchase(&row, from: begin)
      projectLoans(&row, from: begin, next: estateDay(next), recorded: recorded)
      row.value = marketValue(at: end)
      if recorded { replaceWithActual(&row, from: begin) }
      projectTax(&row, start: begin)
      result.append(row)
    }
    return result
  }

  mutating func flag(_ issue: RealEstateProjection.Issue) {
    if !issues.contains(issue) { issues.append(issue) }
  }

  mutating func runRecorded() -> [RealEstatePlanYear] {
    let firstPosting = RealEstatePlanActual.postings(property: property, from: "0001-01-01", through: day).first?.day
    let taxes = property.confirmed(.taxPayment, through: day)
    let firstTaxYear = taxes.compactMap { $0.values["taxYear"].flatMap(Int.init) }.min()
      .map { String(format: "%04d-01-01", $0) }
    let taxByMonth = Dictionary(grouping: taxes) { String($0.day.prefix(7)) }
    guard let firstPosting = [firstPosting, taxes.first?.day, firstTaxYear].compactMap({ $0 }).min(),
      let start = estateDate(String(firstPosting.prefix(7)) + "-01")
    else { return [] }
    let sale = entries.first { $0.kind == .sale && !$0.planned && $0.day <= day }?.day
    let through = min(day, sale ?? day)
    var months: [RealEstatePlanMonth] = []
    var begin = estateDay(start)
    while begin <= through && !Task.isCancelled {
      guard let start = estateDate(begin),
        let next = estateCalendar.date(byAdding: .month, value: 1, to: start),
        let last = estateCalendar.date(byAdding: .day, value: -1, to: next) else { break }
      let end = min(through, estateDay(last))
      var row = RealEstatePlanMonth(end: end)
      row.value = property.fraction > 0 ? property.value(at: end).map { $0 / property.fraction } : nil
      replaceWithActual(&row, from: begin)
      if property.isBeforeHandover(at: end), property.fraction > 0 {
        row.debt = property.constructionLoanDebt(at: end, in: document).map { $0 / property.fraction }
      }
      if let payments = taxByMonth[String(end.prefix(7))], payments.allSatisfy({
        $0.cashAmount != nil && $0.hasCurrentLink(in: document, currency: property.currency)
      }) {
        row.taxPayment = payments.compactMap(\.cashAmount).reduce(0, +)
      }
      row.isRecorded = true
      months.append(row)
      begin = estateDay(next)
    }
    return Dictionary(grouping: months) { String($0.end.prefix(4)) }.sorted { $0.key < $1.key }
      .map { RealEstatePlanYear(id: $0.key, months: $0.value) }
  }

  mutating func projectRent(_ row: inout RealEstatePlanMonth, from begin: String) {
    let leases = entries.filter { $0.kind == .lease && $0.day <= row.end && ($0.values["until"] ?? row.end) >= begin
      && ($0.planned || useActual || includesActivityHistory) }
    let priorPlan = rentPlans.last { $0.day <= row.end }
    if let plan = priorPlan {
      let first = useActual ? max(plan.day, property.handoverDay ?? plan.day) : plan.day
      let fraction = estateFraction(start: first, end: row.end, monthStart: begin, monthEnd: row.end)
      let years = max(0, estateMonths(from: first, to: row.end) / 12)
      let assumptions = RealEstateRentAssumptions(plan)
      let growth = estateGrowth(plan.number("growth") ?? 0, years: years)
      let costs = estateGrowth(plan.number("costGrowth") ?? 0, years: years)
      let gross = estateRound(assumptions.monthlyRent * growth * fraction)
      row.rent = estateRound(assumptions.effectiveMonthlyRent * growth * fraction)
      row.grossRent = gross
      row.vacancyLoss = gross - row.rent
      row.operatingCostRecoveries = plan.number("recoverableAnnual").map {
        estateRound($0 * (1 - assumptions.vacancy) * costs * fraction / 12)
      }
      row.operatingCosts = estateRound(assumptions.annualOwnerCosts * costs * fraction / 12)
      row.reserves = estateRound(assumptions.annualReserves * costs * fraction / 12)
    } else if let futurePlan = rentPlans.first {
      row.grossRent = 0
      row.vacancyLoss = 0
      if futurePlan.number("recoverableAnnual") != nil { row.operatingCostRecoveries = 0 }
    }
    if !leases.isEmpty {
      // A property-wide fallback is replaced by the unit contracts. Lease
      // amounts are prorated for partial months and dated rent increases.
      row.rent = leases.reduce(0) { sum, lease in
        let changes = entries.filter { $0.kind == .rentChange && $0.relatedID == lease.id
          && $0.day <= row.end && (useActual || $0.planned || includesActivityHistory) }
        let start = max(begin, lease.day)
        let last = min(row.end, lease.values["until"] ?? row.end)
        let events = changes.filter { $0.day > start && $0.day <= last }
        let segments = [start] + events.map(\.day)
        let final = estateNextDay(last) ?? last
        let income = zip(segments, Array(segments.dropFirst()) + [final]).reduce(Decimal.zero) { cash, range in
          let terms = changes.last { $0.day <= range.0 } ?? lease
          let fraction = Decimal(estateDays(from: range.0, to: range.1)) / Decimal(max(1, estateDays(from: begin, to: estateNextDay(row.end) ?? row.end)))
          return cash + ((terms.number("amount") ?? 0) + (terms.number("parking") ?? 0)) * fraction
        }
        return sum + estateRound(income)
      }
      // Contract flows describe the let units. The portfolio does not assume
      // any additional potential rent or vacancy for units without a contract.
      row.grossRent = row.rent
      row.vacancyLoss = nil
    }
    for item in events[String(begin.prefix(7)), default: []] where item.kind == .maintenance && item.planned {
      row.operatingCosts += item.number("amount") ?? 0
    }
  }

  mutating func projectPurchase(_ row: inout RealEstatePlanMonth, from begin: String) {
    guard let acquisition, let price = acquisition.number("amount") else { return }
    let method = drawMethod ?? acquisition.values["drawMethod"] ?? "milestones"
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

  mutating func projectLoans(_ row: inout RealEstatePlanMonth, from begin: String, next: String, recorded: Bool) {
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
        ($0.planned ? !recorded : useActual && $0.day <= day) }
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
      if loan.planned, usesPurchaseDraws, !recorded, !explicitDraws, draw == 0, commitments > 0, let purchaseDraw {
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
      let illustrativeRate = ends ? refinancingRate : nil
      if !recorded, ends, let closing, (opening > 0 || plannedDraw > 0), payoff == nil && illustrativeRate == nil {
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
      let rate = illustrativeRate ?? origin.number("rate")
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
      if payments.isEmpty && !recorded && !construction && estateMonths(from: repaymentStart, to: begin) >= grace && plannedAfterDraw > 0 {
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

  func marketValue(at end: String) -> Decimal? {
    let valuations = entries.filter { $0.kind == .valuation && $0.day <= end &&
      ($0.planned || useActual && $0.day <= day) }
    let latest = valuations.last
    let first = latest?.number("amount") ?? acquisition?.number("amount")
    let start = latest?.day ?? completion ?? acquisition?.day ?? end
    guard let first, start <= end else { return nil }
    let growth = marketGrowth ?? acquisition?.number("valueGrowth") ?? 0
    return estateRound(first * estateGrowth(growth, years: max(0, estateMonths(from: start, to: end)/12)))
  }

  mutating func projectTax(_ row: inout RealEstatePlanMonth, start: String) {
    guard let tax, let rate = tax.number("rate"), let basis = tax.number("depreciationBasis"),
      let method = tax.values["depreciationMode"], let rateAfA = tax.number("depreciationRate"),
      let beginAfA = tax.values["depreciationStart"],
      let taxMonth = tax.number("taxMonth").map({ NSDecimalNumber(decimal: $0).intValue }),
      (1...12).contains(taxMonth)
    else { return }
    if let remaining = remainingDepreciation, row.end >= beginAfA {
      let preset = tax.workbookDepreciation
      if referenceYearBasis == nil || start.hasSuffix("-01-01") {
        // In the template only prior regular deductions reduce the next declining installment.
        let priorSpecial = (tax.number("specialBasis") ?? 0) - (remainingSpecial ?? 0)
        referenceYearBasis = remaining + (preset?.special == true ? priorSpecial : 0)
      }
      let declining = preset?.declining ?? (method == "declining")
      let startOfYearRemaining = declining ? referenceYearBasis ?? remaining : basis
      let fraction = estateFraction(start: beginAfA, end: row.end, monthStart: start, monthEnd: row.end)
      let regular = estateRound(startOfYearRemaining * rateAfA / 1200 * fraction)
      let yearIndex = (Int(row.end.prefix(4)) ?? 0) - (Int(beginAfA.prefix(4)) ?? 0)
      var special: Decimal = 0
      if let specialBasis = tax.number("specialBasis"), let specialRate = tax.number("specialRate"),
        let years = tax.number("specialYears"), Decimal(yearIndex) < years, let remainingSpecial {
        special = max(0,min(remainingSpecial,remaining-min(regular,remaining),
          estateRound(specialBasis * specialRate / 1200 * fraction)))
        self.remainingSpecial = remainingSpecial-special
      }
      var parking: Decimal = 0
      if let parkingBasis = tax.number("parkingBasis"), let parkingRate = tax.number("parkingAfARate"), let remainingParking {
        parking = min(remainingParking,estateRound(parkingBasis * parkingRate / 1200 * fraction))
        self.remainingParking = remainingParking-parking
      }
      let building = min(remaining, regular + special)
      row.depreciation = building + parking
      remainingDepreciation = remaining - building
    } else { row.depreciation = 0 }
    let year = Int(row.end.prefix(4)) ?? 0
    let month = Int(row.end.dropFirst(5).prefix(2)) ?? 0
    if row.isRecorded, let interest = row.interest, let construction = row.constructionInterest,
      let commitment = row.commitmentInterest {
      let postings = RealEstatePlanActual.postings(property: property, from: start, through: row.end)
      let expenses = postings.filter { $0.kind == .expense }
      let adjustments = postings.filter { $0.kind == .refund || $0.kind == .settlement }
      let deductions = expenses.compactMap { $0.number("deductible") }.reduce(Decimal.zero,+)
      let adjustmentsForTax = adjustments.compactMap { $0.number("taxableAdjustment") }
      if expenses.allSatisfy({ $0.number("deductible") != nil }), adjustmentsForTax.count == adjustments.count {
        let costs = deductions - adjustmentsForTax.reduce(0, +)
        row.taxableOperatingCosts = costs
        row.taxableIncome = row.rent - costs - interest - construction - commitment - (row.depreciation ?? 0)
      }
    } else if let cash = row.operatingCash, let principal = row.principal {
      row.taxableOperatingCosts = row.operatingCosts
      row.taxableIncome = cash + principal + row.reserves - (row.depreciation ?? 0)
    }
    if let taxable = row.taxableIncome { taxBase += taxable }
    else { incompleteTaxBase = true }
    if month == 12 {
      let key = String(format: "%04d-%02d", year+1, taxMonth)
      row.estimatedTaxForYear = incompleteTaxBase ? nil : estateRound(-taxBase*rate/100)
      deferredTax[key] = row.estimatedTaxForYear
      taxBase = 0
      incompleteTaxBase = false
    }
    row.taxPayment = month == taxMonth && year > (Int(tax.day.prefix(4)) ?? year)
      ? deferredTax[String(row.end.prefix(7))] : 0
  }

  mutating func replaceWithActual(_ row: inout RealEstatePlanMonth, from start: String) {
    let postings = events[String(start.prefix(7)), default: []].filter {
      RealEstatePlanActual.isPosting($0) && $0.day >= start && $0.day <= row.end
    }
    row.grossRent = nil
    row.vacancyLoss = nil
    row.operatingCostRecoveries = nil
    row.loanCashFlow = [:]
    guard let recorded = RealEstatePlanActual.calculate(postings, property: property, document: document) else {
      flag(.brokenPaymentLink)
      row.hasUnavailableBookings = true
      row.interest = nil
      row.principal = nil
      row.constructionInterest = nil
      row.commitmentInterest = nil
      row.debt = nil
      return
    }
    let actual = recorded.amounts
    row.rent = actual[.rent,default:0]
    row.operatingCosts = -actual[.costs,default:0]
    row.reserves = -actual[.reserve,default:0]
    row.interest = -actual[.interest,default:0]
    row.principal = -actual[.principal,default:0]
    row.constructionInterest = -actual[.constructionInterest,default:0]
    row.commitmentInterest = -actual[.commitmentInterest,default:0]
    row.operatingCostRecoveries = recorded.recoveries
    row.loanCashFlow = recorded.loans
    row.debt = property.fraction > 0 ? property.debt(at: row.end, in: document).map { $0 / property.fraction } : nil
    let purchasePayments = events[String(start.prefix(7)), default: []].filter {
      $0.kind == .purchasePayment && !$0.planned && $0.day >= start && $0.day <= row.end
    }
    if !purchasePayments.isEmpty {
      row.purchasePayments = purchasePayments.allSatisfy { $0.hasCurrentLink(in: document, currency: property.currency) }
        ? purchasePayments.compactMap { $0.number("amount") }.reduce(0, +) : nil
    } else if (row.purchasePayments ?? 0) > 0, property.status == .planning {
      row.purchasePayments = nil
    }
    row.isRecorded = true
  }
}

public struct RealEstatePlanActual: Sendable {
  public enum Category: String, Sendable, CaseIterable {
    case rent, costs, reserve, interest, principal, constructionInterest, commitmentInterest
    public func planned(_ month: RealEstatePlanMonth) -> Decimal? {
      switch self {
      case .rent: month.rent
      case .costs: -month.operatingCosts
      case .reserve: -month.reserves
      case .interest: month.interest.map { -$0 }
      case .principal: month.principal.map { -$0 }
      case .constructionInterest: month.constructionInterest.map { -$0 }
      case .commitmentInterest: month.commitmentInterest.map { -$0 }
      }
    }
  }
  public static let categories = Category.allCases
  public let entries: [RealEstateEntry]
  public let plan: [Category: Decimal]
  public let actual: [Category: Decimal]?

  public init(property: RealEstateProperty, document: PortfolioDocument, months: [RealEstatePlanMonth],
    from start: String, through end: String
  ) {
    let available = months.filter { $0.end >= start && $0.end <= end }
    self.entries = Self.postings(property: property, from: start, through: end)
    self.plan = Self.categories.reduce(into: [:]) { result, category in
      let values: [Decimal]
      if let baseline = property.planningBaseline {
        let saved = baseline.months.filter { $0.key >= start && $0.key <= end }
        values = saved.values.compactMap { item in item[category.rawValue].flatMap { try? decimal($0) } }
        if !available.isEmpty, available.allSatisfy({ saved[$0.end] != nil }),
          values.count == saved.count { result[category] = values.reduce(0,+) }
      } else {
        values = available.compactMap(category.planned)
        if !available.isEmpty, values.count == available.count { result[category] = values.reduce(0,+) }
      }
    }
    self.actual = entries.isEmpty && !(property.planningClosedThrough.map { $0 >= end } ?? false) ? nil
      : Self.calculate(entries, property: property, document: document)?.amounts
  }

  public static func postings(property: RealEstateProperty, from start: String, through end: String) -> [RealEstateEntry] {
    property.entries.filter { $0.day >= start && $0.day <= end && isPosting($0) }.sorted(by: estateDateOrder)
  }

  fileprivate static func isPosting(_ entry: RealEstateEntry) -> Bool {
    !entry.planned && (entry.kind.isOperatingCashFlow || entry.kind == .reserve)
  }

  public static func amounts(property: RealEstateProperty, document: PortfolioDocument,
    from start: String, through end: String
  ) -> [Category: Decimal]? {
    calculate(postings(property: property, from: start, through: end), property: property, document: document)?.amounts
  }

  fileprivate static func calculate(_ entries: [RealEstateEntry], property: RealEstateProperty,
    document: PortfolioDocument
  ) -> (amounts: [Category: Decimal], recoveries: Decimal, loans: [UUID?: RealEstateLoanCashFlow])? {
    var result = Dictionary(uniqueKeysWithValues: categories.map { ($0, Decimal.zero) })
    var recoveries: Decimal = 0
    var loans: [UUID?: RealEstateLoanCashFlow] = [:]
    for entry in entries {
      guard entry.hasCurrentLink(in: document, currency: property.currency), let amount = entry.number("amount") else { return nil }
      switch entry.kind {
      case .rent:
        result[.rent,default:0] += amount + (entry.number("parking") ?? 0)
        let utilities = entry.number("utilities") ?? 0
        result[.costs,default:0] += utilities
        recoveries += utilities
      case .payment, .payoff:
        let interest = (entry.number("interest") ?? 0) + (entry.number("fees") ?? 0)
        result[.principal,default:0] -= amount
        result[.interest,default:0] -= interest
        loans[entry.relatedID, default: .init()].principal? += amount
        loans[entry.relatedID, default: .init()].interest? += interest
      case .constructionInterest:
        if entry.values["category"] == "commitment" {
          result[.commitmentInterest,default:0] -= amount
          loans[entry.relatedID, default: .init()].commitmentInterest? += amount
        } else {
          result[.constructionInterest,default:0] -= amount
          loans[entry.relatedID, default: .init()].constructionInterest? += amount
        }
      case .reserve:
        result[.reserve,default:0] += entry.reserveCashAmount ?? 0
      case .settlement:
        let cash = entry.cashAmount ?? 0
        result[.costs,default:0] += cash
        recoveries += cash
      default:
        result[.costs,default:0] += entry.cashAmount ?? 0
      }
    }
    return (result, recoveries, loans)
  }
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

private func estateFraction(start: String, end: String, monthStart: String, monthEnd: String) -> Decimal {
  let days = max(0, estateDays(from: max(start, monthStart), to: min(end, monthEnd)) + 1)
  return Decimal(days) / Decimal(max(1, estateDays(from: monthStart, to: monthEnd) + 1))
}

private func estateDateOrder(_ a: RealEstateEntry, _ b: RealEstateEntry) -> Bool {
  (a.day,a.id.uuidString) < (b.day,b.id.uuidString)
}

private func estateGrowth(_ rate: Decimal, years: Int) -> Decimal {
  (0..<min(80,years)).reduce(Decimal(1)) { acc, _ in acc * max(0, 1 + rate/100) }
}

func estateRound(_ value: Decimal) -> Decimal {
  var input = value
  var result = Decimal.zero
  NSDecimalRound(&result, &input, 2, .plain)
  return result
}

private func estateDifference(_ a: Decimal?, _ b: Decimal?) -> Decimal? {
  guard let a, let b else { return nil }
  return a - b
}

private func add(_ value: Decimal?, to target: inout Decimal?) {
  guard let existing = target, let value else { target = nil; return }
  target = existing + value
}
