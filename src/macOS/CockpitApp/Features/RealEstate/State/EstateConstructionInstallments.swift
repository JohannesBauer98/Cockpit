import Foundation
import PortfolioCore

struct EstateConstructionInstallments: Sendable {
  let rows: [EstateInstallmentProgress]
  let expected: Decimal?
  let paid: Decimal?

  init(milestones: [EstateRecord], through day: String, in document: PortfolioDocument) throws {
    rows = try milestones.map { row in
      try Task.checkCancellation()
      return EstateInstallmentProgress(milestone: row.entry, property: row.owner, through: day, in: document)
    }
    expected = Self.total(rows, amount: \.amounts.expected)
    paid = Self.total(rows, amount: \.amounts.paid)
  }

  private static func total(_ rows: [EstateInstallmentProgress], amount: KeyPath<EstateInstallmentProgress, Decimal?>) -> Decimal? {
    guard !rows.isEmpty else { return nil }
    var total: Decimal = 0
    for row in rows {
      guard let value = row[keyPath: amount] else { return nil }
      total += value
    }
    return total
  }
}

package struct EstateInstallmentProgress: Identifiable, Sendable {
  package enum PaymentStatus: Equatable, Sendable { case scheduled, open, partial, paid, noPayment, unavailable }

  let milestone: RealEstateEntry
  let amounts: RealEstateConstructionInstallment
  package let paymentStatus: PaymentStatus
  package var id: UUID { milestone.id }
  package var paymentPercent: Double? { percentage(amounts.paid) }
  package var drawPercent: Double? { percentage(amounts.disbursed) }

  package init(milestone: RealEstateEntry, property: RealEstateProperty, through day: String, in document: PortfolioDocument) {
    self.milestone = milestone
    amounts = RealEstateConstructionInstallment(milestone: milestone, property: property, through: day, in: document)
    guard let expected = amounts.expected, expected >= 0, let paid = amounts.paid, paid >= 0 else {
      paymentStatus = .unavailable
      return
    }
    if expected == 0 { paymentStatus = .noPayment }
    else if paid >= expected { paymentStatus = .paid }
    else if paid > 0 { paymentStatus = .partial }
    else { paymentStatus = milestone.day > day ? .scheduled : .open }
  }

  private func percentage(_ amount: Decimal?) -> Double? {
    guard let amount, amount >= 0, let expected = amounts.expected, expected > 0 else { return nil }
    return NSDecimalNumber(decimal: amount / expected * 100).doubleValue
  }
}
