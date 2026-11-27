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

  func calculate(property: RealEstateProperty, document: PortfolioDocument) -> RealEstateProjection {
    property.projection(in: document, at: report.day, horizon: horizon, useActual: useActual)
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
  let usage: EstateUnitUsage
  let hasConfirmedLoan: Bool
  let construction: EstatePurchaseProgress?

  init(property: RealEstateProperty, document: PortfolioDocument, day: String) {
    let building = property.isBeforeHandover(at: day)
    value = building ? nil : property.value(at: day)
    debt = building
      ? property.constructionLoanDebt(at: day, in: document) : property.debt(at: day, in: document)
    cash = building ? nil : property.cashFlow(from: String(day.prefix(7)) + "-01", through: day, in: document)
    valuationDay = property.confirmed(.valuation, through: day).last?.day
    usage = EstateUnitUsage(property: property, units: property.entries.filter { $0.kind == .unit }, at: day)
    hasConfirmedLoan = property.entries.contains { $0.kind == .loan && !$0.planned && $0.day <= day }
    construction = building ? EstatePurchaseProgress(property: property, document: document, at: day) : nil
  }
}

struct EstatePurchaseProgress: Sendable {
  let price: Decimal?
  let paid: Decimal?
  let next: EstateInstallmentProgress?
  var paidFraction: Decimal? {
    guard let price, price > 0, let paid else { return nil }
    return paid / price
  }

  init(property: RealEstateProperty, document: PortfolioDocument, at day: String) {
    price = (property.confirmed(.acquisition, through: day).last
      ?? property.entries.first { $0.kind == .acquisition && $0.planned })?.number("amount")
    paid = EstateConstructionBookings.sum(property.confirmed(.purchasePayment, through: day)
      .map { EstateRecord(owner: property, entry: $0) }, in: document)
    next = RealEstateEntry.planningMilestones(in: property.entries)
      .sorted { ($0.day, $0.name) < ($1.day, $1.name) }
      .lazy.map { EstateInstallmentProgress(milestone: $0, property: property, through: day, in: document) }
      .first { ($0.amounts.outstandingPayment ?? 0) > 0 }
  }
}

struct EstateInventoryReport: Sendable {
  struct Notice: Sendable {
    let property: RealEstateProperty
    let title: String
    let day: String
    let amount: Decimal?
  }

  let totals: RealEstateSummary
  let holdings: [UUID: EstateHoldingValues]
  let openRent: Notice?
  let nextInstallment: Notice?

  init(document: PortfolioDocument, at day: String) throws {
    let month = String(day.prefix(7))
    totals = RealEstateSummary(document: document, at: day, from: month + "-01")
    var values: [UUID: EstateHoldingValues] = [:]
    var rent: Notice?
    var installment: Notice?
    for property in document.realEstate ?? [] {
      try Task.checkCancellation()
      let holding = EstateHoldingValues(property: property, document: document, day: day)
      values[property.id] = holding
      if property.belongsToHoldings(at: day) {
        for position in RealEstateRentPosition.monthly(month, through: day, property: property, in: document)
          where position.dueOn <= day && position.dueOn < (rent?.day ?? "9999-12-31") {
          if let amount = position.remaining, amount > 0 {
            rent = Notice(property: property, title: position.lease.name, day: position.dueOn, amount: amount)
          }
        }
      }
      if let next = holding.construction?.next, next.milestone.day < (installment?.day ?? "9999-12-31") {
        installment = Notice(property: property, title: next.milestone.name, day: next.milestone.day,
          amount: next.amounts.outstandingPayment)
      }
    }
    holdings = values
    openRent = rent
    nextInstallment = installment
  }
}

struct EstatePropertyReport: Sendable {
  let values: EstateHoldingValues
  let grossYield: Decimal?

  init(property: RealEstateProperty, document: PortfolioDocument, at day: String) {
    values = EstateHoldingValues(property: property, document: document, day: day)
    grossYield = property.grossRentalYield(at: day)
  }
}

struct EstateFinancingValues: Sendable {
  let debt: RealEstateFinancingReport
  let contracts: [EstateLoanContract]

  init(properties: [RealEstateProperty], document: PortfolioDocument, at day: String) throws {
    debt = RealEstateFinancingReport(properties: properties, document: document, at: day)
    try Task.checkCancellation()
    contracts = try properties.flatMap { property -> [EstateLoanContract] in
      try Task.checkCancellation()
      let loans = property.entries.filter { $0.kind == .loan }
      guard !loans.isEmpty else { return [] }
      let terms = property.withWorkbookTerms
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
    self.fixedRateEnd = fixedRateEnd
  }
}
