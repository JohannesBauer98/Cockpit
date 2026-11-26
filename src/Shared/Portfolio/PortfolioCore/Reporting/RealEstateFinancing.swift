import Foundation

/// Known loan balances remain available even when the total is incomplete.
public struct RealEstateFinancingReport: Sendable {
  public struct Loan: Identifiable, Sendable {
    public let property: RealEstateProperty
    public let entry: RealEstateEntry
    public var id: UUID { entry.id }
  }

  public struct Balances: Sendable {
    public let day: String
    public let byLoan: [UUID: Decimal]
    public let total: Decimal?
    public var confirmedSubtotal: Decimal? { byLoan.isEmpty ? nil : byLoan.values.reduce(0, +) }
  }

  public let loans: [Loan]
  public let history: [Balances]
  public let commitments: Decimal?
  public let remainingCredit: Decimal?
  public let missingBalances: [Loan]
  public let missingLoans: [RealEstateProperty]
  public let hasMissingExchangeRates: Bool

  public var current: Balances { history[history.count - 1] }

  public init(properties: [RealEstateProperty], document: PortfolioDocument, at day: String) {
    let bookedLoans = properties.flatMap { property in
      property.entries.filter { $0.kind == .loan && $0.day <= day }
        .map { Loan(property: property, entry: $0) }
    }
    let fx = try? PortfolioFX(document)
    func convert(_ amount: Decimal, property: RealEstateProperty, at date: String) -> Decimal? {
      let share = amount * property.fraction
      if share == 0 || property.currency == document.baseCurrency { return share }
      guard let raw = try? fx?.convert(decimalString(share), from: property.currency,
        to: document.baseCurrency, date: date) else { return nil }
      return try? decimal(raw)
    }
    func activeLoans(at date: String) -> [Loan] {
      bookedLoans.filter { loan in
        loan.entry.day <= date && (loan.property.isBeforeHandover(at: date) || loan.property.belongsToHoldings(at: date))
          && (!loan.entry.planned || loan.property.hasConfirmedPrincipal(for: loan.entry, through: date))
      }
    }
    func withoutLoanRecords(at date: String, active: [Loan]) -> [RealEstateProperty] {
      let financedIDs = Set(active.map(\.property.id))
      return properties.filter { $0.belongsToHoldings(at: date) && !$0.debtFree && !financedIDs.contains($0.id) }
    }
    let active = activeLoans(at: day)
    let eventDays = properties.flatMap(\.entries).filter {
      !$0.planned && $0.day <= day &&
        ($0.kind.isDebtMovement || [.loan, .balance, .acquisition, .sale].contains($0.kind))
    }.map(\.day)
    let handovers = properties.compactMap(\.handoverDay).filter { $0 <= day }
    let dates = Set(eventDays + handovers + [day]).sorted()
    var history: [Balances] = []
    for date in dates {
      if Task.isCancelled { break }
      let active = activeLoans(at: date)
      var byLoan: [UUID: Decimal] = [:]
      for loan in active {
        if let amount = loan.property.observedLoanBalance(for: loan.entry, through: date, in: document),
          let converted = convert(amount, property: loan.property, at: date) {
          byLoan[loan.id] = converted
        }
      }
      let complete = byLoan.count == active.count && withoutLoanRecords(at: date, active: active).isEmpty
      let hasFinancingContext = !active.isEmpty || properties.contains { $0.belongsToHoldings(at: date) }
      history.append(Balances(day: date, byLoan: byLoan,
        total: complete && hasFinancingContext ? byLoan.values.reduce(0, +) : nil))
    }
    if history.last?.day != day { history.append(Balances(day: day, byLoan: [:], total: nil)) }

    func currentTotal(_ amount: (Loan) -> Decimal?) -> Decimal? {
      guard !active.isEmpty else { return nil }
      var total: Decimal = 0
      for loan in active {
        guard let value = amount(loan), let converted = convert(value, property: loan.property, at: day)
        else { return nil }
        total += converted
      }
      return total
    }

    let missing = active.filter { $0.property.observedLoanBalance(for: $0.entry, through: day, in: document) == nil }
    self.loans = bookedLoans.filter { !$0.entry.planned || $0.property.hasConfirmedPrincipal(for: $0.entry, through: day) }
    self.history = history
    self.missingBalances = missing
    self.missingLoans = withoutLoanRecords(at: day, active: active)
    self.hasMissingExchangeRates = (history.last?.byLoan.count ?? 0) + missing.count < active.count
    self.commitments = currentTotal { $0.entry.planned ? nil : $0.entry.number("amount") }
    self.remainingCredit = currentTotal { $0.entry.planned ? nil : $0.property.remainingCredit(for: $0.entry, through: day, in: document) }
  }
}

extension RealEstateEntry {
  package var tracksLoanFromStart: Bool {
    get { kind == .loan && values["trackFromStart"] == "1" }
    set { values["trackFromStart"] = newValue ? "1" : nil }
  }
}

public extension RealEstateProperty {
  func hasConfirmedPrincipal(for loan: RealEstateEntry, through day: String) -> Bool {
    entries.contains { !$0.planned && $0.relatedID == loan.id && $0.day >= loan.day && $0.day <= day &&
      ($0.kind == .balance || $0.kind.isDebtMovement) }
  }

  func observedLoanBalance(for loan: RealEstateEntry, through day: String, in document: PortfolioDocument) -> Decimal? {
    balance(for: loan, at: day, in: document)
  }

  internal func loanBalance(for loan: RealEstateEntry, through day: String, in document: PortfolioDocument?) -> Decimal? {
    guard loan.kind == .loan, loan.day <= day,
      !loan.planned || hasConfirmedPrincipal(for: loan, through: day) else { return nil }
    let statement = confirmed(.balance, through: day).last { $0.relatedID == loan.id }
    let movements = entries.filter { entry in
      !entry.planned && entry.relatedID == loan.id && entry.kind.isDebtMovement && entry.day <= day
        && (statement.map { entry.day > $0.day } ?? true)
    }
    var balance: Decimal = 0
    if let statement {
      guard statement.day >= loan.day, let amount = statement.number("amount"), amount >= 0 else { return nil }
      balance = amount
    } else if !loan.tracksLoanFromStart && !movements.contains(where: { $0.kind == .draw }) {
      return nil
    }
    var dailyPrincipal: [String: Decimal] = [:]
    for movement in movements {
      guard movement.day >= loan.day, let amount = movement.number("amount"), amount >= 0,
        document.map({ movement.hasCurrentLink(in: $0, currency: currency) }) ?? true else { return nil }
      dailyPrincipal[movement.day, default: 0] += movement.kind == .draw ? amount : -amount
    }
    for date in dailyPrincipal.keys.sorted() {
      balance += dailyPrincipal[date, default: 0]
      guard balance >= 0 else { return nil }
    }
    return balance
  }

  func confirmedDrawdowns(for loan: RealEstateEntry, through day: String, in document: PortfolioDocument) -> Decimal? {
    let draws = confirmed(.draw, through: day).filter { $0.relatedID == loan.id }
    var amount: Decimal = 0
    for draw in draws {
      guard draw.day >= loan.day, let value = draw.number("amount"), value >= 0,
        draw.hasCurrentLink(in: document, currency: currency) else { return nil }
      amount += value
    }
    return amount
  }

  func remainingCredit(for loan: RealEstateEntry, through day: String, in document: PortfolioDocument) -> Decimal? {
    guard let limit = loan.number("amount"), limit >= 0 else { return nil }
    let draws = confirmed(.draw, through: day)
    let loanIDs = Set(entries.filter { $0.kind == .loan }.map(\.id))
    guard draws.allSatisfy({ $0.relatedID.map { loanIDs.contains($0) } ?? false }) else { return nil }
    let related = draws.filter { $0.relatedID == loan.id }
    let amounts = related.compactMap { draw -> Decimal? in
      guard draw.day >= loan.day, draw.hasCurrentLink(in: document, currency: currency),
        let amount = draw.number("amount"),
        amount >= 0 else { return nil }
      return amount
    }
    guard amounts.count == related.count else { return nil }
    if observedLoanBalance(for: loan, through: day, in: document) == 0,
      confirmed(.payoff, through: day).contains(where: { $0.relatedID == loan.id }) {
      return 0
    }
    // A statement may be the only record of an older disbursement. In that
    // case the unused commitment cannot be determined from the ledger.
    var drawn: Decimal = 0
    var index = 0
    for statement in confirmed(.balance, through: day) where statement.relatedID == loan.id {
      while index < related.count && related[index].day <= statement.day {
        drawn += amounts[index]
        index += 1
      }
      guard let balance = statement.number("amount"), balance <= drawn else { return nil }
    }
    return max(0, limit - amounts.reduce(0, +))
  }
}
