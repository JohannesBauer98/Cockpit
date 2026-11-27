import Foundation

/// Dated values for the holdings and property valuation charts.
public struct RealEstateHoldingsHistory: Sendable {
  public struct Point: Sendable, Equatable {
    public let day: String
    public let value: Decimal?
    public let debt: Decimal?
    public var equity: Decimal? { value.flatMap { value in debt.map { value - $0 } } }
  }

  public let points: [Point]

  public init(document: PortfolioDocument, through end: String, from start: String?, valueOnly: Bool = false) throws {
    let properties = document.realEstate ?? []
    let entries = properties.flatMap(\.entries).filter { !$0.planned && $0.day <= end }
    let eventDays = entries.filter { entry in
      entry.kind.isDebtMovement || [.acquisition, .sale, .valuation, .balance].contains(entry.kind)
    }.map(\.day)
    guard !eventDays.isEmpty else { points = []; return }
    let statusDates = properties.flatMap { [$0.archivedOn, $0.handoverDay].compactMap { $0 } }.filter { $0 <= end }
    let dates = Set(eventDays + statusDates + [end] + (start.map { [$0] } ?? [])).sorted()
    let linkedIDs = Set(entries.compactMap(\.transactionID))
    var transactions: [String: Transaction] = [:]
    if !valueOnly && !linkedIDs.isEmpty {
      for (index, transaction) in document.transactions.enumerated() {
        if index.isMultiple(of: 256) { try Task.checkCancellation() }
        if linkedIDs.contains(transaction.id), transactions[transaction.id] == nil {
          transactions[transaction.id] = transaction
        }
      }
    }
    let index = try properties.filter { $0.status != .planning }.map { property in
      try Task.checkCancellation()
      return Holding(property, transactions: transactions, through: end, valueOnly: valueOnly)
    }
    let fx = try? PortfolioFX(document)
    func converted(_ amount: Decimal?, currency: String, at day: String) -> Decimal? {
      guard let amount else { return nil }
      if currency == document.baseCurrency { return amount }
      guard let raw = try? fx?.convert(decimalString(amount), from: currency, to: document.baseCurrency, date: day)
      else { return nil }
      return try? decimal(raw)
    }
    points = try dates.filter { day in start.map { day >= $0 } ?? true }.map { day in
      try Task.checkCancellation()
      var value: Decimal? = 0
      var debt: Decimal? = valueOnly ? nil : 0
      for holding in index where holding.contains(day) {
        if let subtotal = value, let amount = converted(holding.value(at: day), currency: holding.currency, at: day) {
          value = subtotal + amount
        } else { value = nil }
        if let subtotal = debt, let amount = converted(holding.debt(at: day), currency: holding.currency, at: day) {
          debt = subtotal + amount
        } else { debt = nil }
        if value == nil && debt == nil { break }
      }
      return Point(day: day, value: value, debt: debt)
    }
  }
}

private extension RealEstateHoldingsHistory {
  struct Holding {
    let currency: String
    let share: Decimal
    let debtFree: Bool
    let status: RealEstateStatus
    let purchase: String?
    let sale: String?
    let archivedOn: String?
    let handover: String?
    let valuations: [RealEstateEntry]
    let loans: [RealEstateEntry]
    let balances: [UUID?: LoanHistory]

    init(_ property: RealEstateProperty, transactions: [String: Transaction], through end: String, valueOnly: Bool) {
      currency = property.currency
      share = property.fraction
      debtFree = property.debtFree
      status = property.status
      archivedOn = property.archivedOn
      handover = property.handoverDay
      let entries = property.entries.filter { !$0.planned }.sorted {
        ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString)
      }
      purchase = entries.first { $0.kind == .acquisition }?.day
      sale = entries.first { $0.kind == .sale }?.day
      valuations = entries.filter { $0.kind == .valuation && $0.day <= end }
      loans = valueOnly ? [] : entries.filter { $0.kind == .loan && $0.day <= end }
      balances = valueOnly ? [:] : Dictionary(grouping: entries.filter {
        $0.day <= end && ($0.kind == .balance || $0.kind.isDebtMovement)
      }, by: \.relatedID).mapValues { records in
        LoanHistory(records) { entry in
          entry.hasCurrentLink(currency: property.currency) { transactions[$0] }
        }
      }
    }

    func contains(_ day: String) -> Bool {
      if status == .archived, archivedOn.map({ day < $0 }) != true { return false }
      if let handover, day < handover { return false }
      if let purchase, purchase > day { return false }
      if let sale { return day < sale }
      return status == .owned || status == .archived
    }

    func value(at day: String) -> Decimal? {
      valuations.lastThrough(day, date: \.day)?.number("amount").map { $0 * share }
    }

    func debt(at day: String) -> Decimal? {
      for (loanID, history) in balances {
        if let invalid = history.invalidDates.lastThrough(day, date: \.self),
          loanID == nil || (history.statements.lastThrough(day, date: \.day)?.day ?? "") < invalid { return nil }
      }
      let active = loans.prefix { $0.day <= day }
      if active.isEmpty { return debtFree ? 0 : nil }
      var total: Decimal = 0
      for loan in active {
        guard let balance = balances[loan.id]?.balance(at: day) else { return nil }
        total += balance
      }
      return total * share
    }
  }

  struct LoanHistory {
    struct Movement {
      let day: String
      let cumulative: Decimal
    }

    let statements: [RealEstateEntry]
    let movements: [Movement]
    let invalidDates: [String]

    init(_ records: [RealEstateEntry], hasCurrentLink: (RealEstateEntry) -> Bool) {
      statements = records.filter { $0.kind == .balance }
      let entries = records.filter { $0.kind.isDebtMovement }
      invalidDates = entries.filter { !hasCurrentLink($0) }.map(\.day)
      var cumulative: Decimal = 0
      movements = entries.map { entry in
        let amount = entry.number("amount") ?? 0
        cumulative += entry.kind == .draw ? amount : -amount
        return Movement(day: entry.day, cumulative: cumulative)
      }
    }

    func balance(at day: String) -> Decimal? {
      guard let statement = statements.lastThrough(day, date: \.day), let opening = statement.number("amount") else { return nil }
      let through = movements.lastThrough(day, date: \.day)?.cumulative ?? 0
      let before = movements.lastThrough(statement.day, date: \.day)?.cumulative ?? 0
      let balance = opening + (through - before)
      return balance >= 0 ? balance : nil
    }
  }
}

private extension Array {
  func lastThrough(_ day: String, date: KeyPath<Element, String>) -> Element? {
    var lower = 0
    var upper = count
    while lower < upper {
      let middle = lower + (upper - lower) / 2
      if self[middle][keyPath: date] <= day { lower = middle + 1 }
      else { upper = middle }
    }
    return lower == 0 ? nil : self[lower - 1]
  }
}
