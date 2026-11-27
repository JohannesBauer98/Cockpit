import AppContracts
import AppPresentation
import Combine
import Foundation
import OSLog
import PortfolioCore

struct EstateReportKey: Hashable, Sendable {
  let document: DocumentStamp
  let day: String
  var from: String? = nil
  var propertyID: UUID? = nil
}

struct EstateProjectionRequest: Hashable, Sendable {
  let report: EstateReportKey
  let horizon: Int
  var useActual = true
  var exampleTax = false
  var drawMethod: String? = nil
  var refinancing: Decimal? = nil

  func calculate(property: RealEstateProperty, document: PortfolioDocument) -> RealEstateProjection {
    let input = exampleTax ? property.withIllustrativeTax(at: report.day) : property
    return input.projection(in: document, at: report.day, horizon: horizon, useActual: useActual,
      drawMethod: drawMethod, refinancingRate: refinancing)
  }
}

struct EstateEditorPreviewRequest: Hashable, Sendable {
  struct Entry: Hashable, Sendable {
    struct Field: Hashable, Sendable {
      let key: String
      let value: String
    }

    let id: UUID
    let day: String
    let planned: Bool
    let relatedID: UUID?
    let transactionID: String?
    let fields: [Field]

    init(_ entry: RealEstateEntry) {
      id = entry.id
      day = entry.day
      planned = entry.planned
      relatedID = entry.relatedID
      transactionID = entry.transactionID
      fields = entry.values.sorted { $0.key < $1.key }.map { .init(key: $0.key, value: $0.value) }
    }
  }

  let report: EstateReportKey
  let horizon: Int
  let entries: [Entry]
}

package enum EstateReportPhase<Value> {
  case loading
  case loaded(Value)
  case failed(String)

  package var value: Value? {
    if case .loaded(let value) = self { return value }
    return nil
  }

  package var isLoading: Bool {
    if case .loading = self { return true }
    return false
  }

  package var error: String? {
    if case .failed(let error) = self { return error }
    return nil
  }
}

@MainActor package final class EstateReportLoader<Key: Hashable & Sendable, Value: Sendable>: ObservableObject {
  @Published private var results: [Key: Value] = [:]
  @Published private var failure: (Key, String)?
  private var recent: [Key] = []
  private var active: UUID?
  private var document: DocumentStamp?
  private let capacity: Int

  package init(capacity: Int = 4) { self.capacity = max(1, capacity) }

  package func phase(for key: Key) -> EstateReportPhase<Value> {
    if let result = results[key] { return .loaded(result) }
    if let failure, failure.0 == key { return .failed(failure.1) }
    return .loading
  }

  package func load(_ key: Key, document: DocumentStamp, interval: StaticString,
    calculate: @escaping @Sendable () throws -> Value
  ) async {
    guard !Task.isCancelled else { return }
    let request = UUID()
    active = request
    if self.document != document {
      self.document = document
      results = [:]
      recent = []
    }
    failure = nil
    if results[key] != nil {
      markRecent(key)
      return
    }
    do {
      let value = try await calculateReport {
        let signposter = OSSignposter(subsystem: "Cockpit", category: "Real Estate Reports")
        let state = signposter.beginInterval(interval)
        defer { signposter.endInterval(interval, state) }
        try Task.checkCancellation()
        return try calculate()
      }
      guard !Task.isCancelled, active == request else { return }
      var next = results
      next[key] = value
      markRecent(key)
      if recent.count > capacity { next.removeValue(forKey: recent.removeFirst()) }
      results = next
    } catch {
      guard !Task.isCancelled, active == request else { return }
      failure = (key, error.localizedDescription)
    }
  }

  private func markRecent(_ key: Key) {
    recent.removeAll { $0 == key }
    recent.append(key)
  }
}

struct EstateHoldingValues: Sendable {
  let value: Decimal?
  let debt: Decimal?
  let cash: Decimal?
  var equity: Decimal? { value.flatMap { amount in debt.map { amount - $0 } } }
  let valuationDay: String?
  let hasConfirmedLoan: Bool

  init(property: RealEstateProperty, document: PortfolioDocument, day: String) {
    value = property.status == .planning ? nil : property.value(at: day)
    debt = property.status == .planning ? nil : property.debt(at: day, in: document)
    cash = property.status == .planning ? nil : property.cashFlow(from: String(day.prefix(7)) + "-01", through: day, in: document)
    valuationDay = property.confirmed(.valuation, through: day).last?.day
    hasConfirmedLoan = property.entries.contains { $0.kind == .loan && !$0.planned && $0.day <= day }
  }
}

struct EstateInventoryReport: Sendable {
  struct Financing: Sendable {
    let id: UUID
    let name: String
    let equity: Decimal
    let debt: Decimal
  }

  let totals: RealEstateSummary
  let holdings: [UUID: EstateHoldingValues]
  let financing: [Financing]

  init(document: PortfolioDocument, at day: String) throws {
    totals = RealEstateSummary(document: document, at: day, from: String(day.prefix(7)) + "-01")
    let fx = try? PortfolioFX(document)
    func convert(_ value: Decimal, from currency: String) -> Decimal? {
      if currency == document.baseCurrency { return value }
      guard let raw = try? fx?.convert(NSDecimalNumber(decimal: value).stringValue,
        from: currency, to: document.baseCurrency, date: day) else { return nil }
      return WorkbenchFormat.decimal(raw)
    }
    var values: [UUID: EstateHoldingValues] = [:]
    var financing: [Financing] = []
    for property in document.realEstate ?? [] {
      try Task.checkCancellation()
      let row = EstateHoldingValues(property: property, document: document, day: day)
      values[property.id] = row
      if property.belongsToHoldings(at: day), let equity = row.equity, equity >= 0, let debt = row.debt,
        let equity = convert(equity, from: property.currency), let debt = convert(debt, from: property.currency) {
        financing.append(.init(id: property.id, name: property.name, equity: equity, debt: debt))
      }
    }
    self.holdings = values
    self.financing = financing
  }
}

struct EstatePropertyReport: Sendable {
  let values: EstateHoldingValues
  let forecast: RealEstateProjection?
  let grossYield: Decimal?

  init(property: RealEstateProperty, document: PortfolioDocument, at day: String) {
    values = EstateHoldingValues(property: property, document: document, day: day)
    forecast = property.status == .planning ? property.projection(in: document, at: day, horizon: 10) : nil
    grossYield = property.grossRentalYield(at: day)
  }
}

struct EstateFinancingValues: Sendable {
  let debt: RealEstateFinancingReport
  let payments: RealEstateCashTotals?
  let contracts: [EstateLoanContract]

  init(properties: [RealEstateProperty], document: PortfolioDocument, at day: String) throws {
    debt = RealEstateFinancingReport(properties: properties, document: document, at: day)
    try Task.checkCancellation()
    payments = RealEstateCashTotals.financingPayments(properties, from: String(day.prefix(7)) + "-01", through: day, in: document)
    contracts = try properties.flatMap { property -> [EstateLoanContract] in
      try Task.checkCancellation()
      let loans = property.entries.filter { $0.kind == .loan }
      guard !loans.isEmpty else { return [] }
      let terms = property.withNativePlanningInputs
      return try loans.map { loan in
        try Task.checkCancellation()
        return EstateLoanContract(owner: property, loan: loan, at: day, in: document,
          fixedRateEnd: terms.entries.first(where: { $0.id == loan.id })?.projectedFixedRateEnd)
      }
    }
  }
}

package struct EstateLoanContract: Identifiable, Sendable {
  let owner: RealEstateProperty
  let loan: RealEstateEntry
  let commitment: Decimal?
  let drawn: Decimal?
  let remaining: Decimal?
  let balance: Decimal?
  let statementDay: String?
  let paid: RealEstateCashTotals?
  let fixedRateEnd: String?

  package var id: UUID { loan.id }

  /// Only show the share when the ledger accounts for the available credit.
  package var drawnShare: Double? {
    guard let commitment, commitment > 0, let drawn, let remaining,
      drawn + remaining == commitment, drawn > 0 || balance == 0 else { return nil }
    return NSDecimalNumber(decimal: drawn / commitment).doubleValue
  }

  package init(owner: RealEstateProperty, loan: RealEstateEntry, at day: String, in document: PortfolioDocument,
    fixedRateEnd: String?
  ) {
    self.owner = owner
    self.loan = loan
    commitment = loan.number("amount")
    drawn = owner.confirmedDrawdowns(for: loan, through: day, in: document)
    remaining = loan.planned ? nil : owner.remainingCredit(for: loan, through: day, in: document)
    balance = owner.observedLoanBalance(for: loan, through: day, in: document)
    statementDay = owner.confirmed(.balance, through: day).last { $0.relatedID == loan.id }?.day
    paid = RealEstateCashTotals.financingPayments([owner], through: day, loanID: loan.id, in: document)
    self.fixedRateEnd = fixedRateEnd
  }
}

struct EstateComparisonRequest: Hashable, Sendable {
  let report: EstateReportKey
  let baselineIndex: Int
}

struct EstateComparisonReport: Sendable {
  let total: RealEstatePlanActual
  let months: [String: RealEstatePlanActual]
  let debt: Decimal?

  init(property: RealEstateProperty, document: PortfolioDocument, year: RealEstatePlanYear, through end: String) throws {
    total = RealEstatePlanActual(property: property, document: document, months: year.months,
      from: year.id + "-01-01", through: end)
    debt = property.fraction > 0 ? property.debt(at: end, in: document).map { $0 / property.fraction } : nil
    var snapshots: [String: RealEstatePlanActual] = [:]
    for month in year.months where month.end <= end {
      try Task.checkCancellation()
      snapshots[month.end] = RealEstatePlanActual(property: property, document: document, months: [month],
        from: String(month.end.prefix(7)) + "-01", through: month.end)
    }
    months = snapshots
  }
}
