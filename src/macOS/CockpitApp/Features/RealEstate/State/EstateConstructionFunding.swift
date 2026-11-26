import AppPresentation
import Foundation
import PortfolioCore

struct EstateConstructionProjection: Sendable {
  let months: [RealEstatePlanMonth]
  let interestPlan: RealEstatePlanYear?
  let purchasePrice: Decimal?

  init(months: [RealEstatePlanMonth], interestPlan: RealEstatePlanYear?, purchasePrice: Decimal? = nil) {
    self.months = months
    self.interestPlan = interestPlan
    self.purchasePrice = purchasePrice
  }

  init(property: RealEstateProperty, document: PortfolioDocument, request: EstateProjectionRequest) throws {
    let forecast = request.calculate(property: property, document: document)
    try Task.checkCancellation()
    let plan = property.projection(in: document, at: request.report.day, horizon: 1, useActual: false)
    let year = String(request.report.day.prefix(4))
    self.init(months: forecast.months, interestPlan: plan.years.first { $0.id == year }, purchasePrice: forecast.purchasePrice)
  }
}

struct EstateConstructionBookings: Sendable {
  let records: [EstateRecord]
  let purchases: Decimal?
  let draws: Decimal?
  let incomplete: Bool

  static func byMonth(_ rows: [EstateRecord], through day: String, in document: PortfolioDocument) throws
    -> [String: Self]
  {
    let actual = rows.filter { !$0.entry.planned && $0.entry.day <= day && [.purchasePayment, .draw].contains($0.entry.kind) }
    return try Dictionary(grouping: actual) { String($0.entry.day.prefix(7)) }.mapValues { rows in
      try Task.checkCancellation()
      let purchases = rows.filter { $0.entry.kind == .purchasePayment }
      let draws = rows.filter { $0.entry.kind == .draw }
      let paid = purchases.isEmpty ? nil : sum(purchases, in: document)
      let drawn = draws.isEmpty ? nil : sum(draws, in: document)
      return Self(records: rows, purchases: paid, draws: drawn,
        incomplete: (paid == nil && !purchases.isEmpty) || (drawn == nil && !draws.isEmpty))
    }
  }

  static func sum(_ rows: [EstateRecord], in document: PortfolioDocument) -> Decimal? {
    var total: Decimal = 0
    for row in rows {
      guard let amount = row.entry.number("amount"), row.entry.hasCurrentLink(in: document, currency: row.owner.currency)
      else { return nil }
      total += amount
    }
    return total
  }
}

struct EstateConstructionFundingMonth: Identifiable {
  let end: String
  let plan: RealEstatePlanMonth?
  let bookings: EstateConstructionBookings?

  var id: String { end }
  var values: [Decimal?] {
    [plan?.scheduledPurchaseInstallments, bookings?.purchases, plan?.scheduledClosingCosts, plan?.plannedDrawdowns, bookings?.draws]
  }
  var hasActivity: Bool { bookings != nil || incomplete || values.contains { ($0 ?? 0) != 0 } }
  var incomplete: Bool {
    bookings?.incomplete == true || plan.map { $0.scheduledPurchaseInstallments == nil || $0.scheduledClosingCosts == nil } == true
  }
  var plannedPayments: Decimal? {
    guard let plan, let purchase = plan.scheduledPurchaseInstallments, let fees = plan.scheduledClosingCosts else { return nil }
    return purchase + fees
  }

  static func months(plan: [RealEstatePlanMonth], bookings: [String: EstateConstructionBookings]) -> [Self] {
    let projection = Dictionary(uniqueKeysWithValues: plan.map { (String($0.end.prefix(7)), $0) })
    return Set(projection.keys).union(bookings.keys).sorted().compactMap { key in
      let month = projection[key]
      guard let end = month?.end ?? monthEnd(key) else { return nil }
      return Self(end: end, plan: month, bookings: bookings[key])
    }
  }

  private static func monthEnd(_ key: String) -> String? {
    guard let date = WorkbenchFormat.day(key + "-01"),
      let end = WorkbenchFormat.calendar.date(byAdding: DateComponents(month: 1, day: -1), to: date)
    else { return nil }
    return WorkbenchFormat.iso(end)
  }
}
