import Foundation

package struct RealEstateInstallmentPayment {
  package enum Funding {
    case equity
    case direct(loanID: UUID, amount: Decimal)
    case existing(drawID: UUID)
  }

  package enum InputError: Error {
    case paymentDate, openAmount, paymentAmount, loan, disbursementAmount
    case creditUnavailable, creditExceeded, installmentFundingExceeded, existingDraw
    case invalidFundingLink
  }

  package struct AvailableDraw: Identifiable {
    package let draw: RealEstateEntry
    package let loan: RealEstateEntry
    package let available: Decimal
    package var id: UUID { draw.id }
  }

  package struct Result {
    package let property: RealEstateProperty
    package let paid: Decimal
    package let funded: Decimal
    package let outstanding: Decimal
    package let loan: RealEstateEntry?
    package let balance: Decimal?
    package let available: Decimal?
  }

  private static let allRecordings = "9999-12-31"

  package let property: RealEstateProperty
  package let milestone: RealEstateEntry
  package let document: PortfolioDocument
  package let day: String

  package init(property: RealEstateProperty, milestone: RealEstateEntry, document: PortfolioDocument, day: String) {
    self.property = property
    self.milestone = milestone
    self.document = document
    self.day = day
  }

  package var installment: RealEstateConstructionInstallment {
    RealEstateConstructionInstallment(milestone: milestone, property: property, through: day, in: document,
      includeRecordingsThrough: Self.allRecordings)
  }

  package var loans: [RealEstateEntry] {
    property.entries.filter { $0.kind == .loan && $0.day <= day }
      .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
  }

  package func remainingCredit(for loan: RealEstateEntry) -> Decimal? {
    property.remainingCredit(for: loan, through: Self.allRecordings, in: document)
  }

  package var existingDraws: [AvailableDraw] {
    let milestoneID = milestone.id.uuidString
    let eligibleLoans = loans
    let payments = property.confirmed(.purchasePayment, through: Self.allRecordings)
      .filter { $0.values["milestoneID"] == milestoneID }
    // Older payments have no explicit allocation. Reserve their amounts against
    // already attributed draws in date order to avoid offering those funds again.
    var legacyPaid = max(0, payments.filter { $0.values["installmentFunding"] == nil }
      .compactMap { $0.number("amount") }.reduce(0, +))
    let assigned = Dictionary(grouping: payments.compactMap { entry -> (String, Decimal)? in
      guard let id = entry.values["recordID"], let amount = entry.number("fundedAmount") else { return nil }
      return (id, amount)
    }, by: { $0.0 }).mapValues { $0.map { $0.1 }.reduce(0, +) }
    let fundingGap = installment.fundingGap
    return property.confirmed(.draw, through: day).compactMap { draw in
      guard let loan = eligibleLoans.first(where: { $0.id == draw.relatedID && $0.day <= draw.day }),
        let amount = draw.number("amount"), amount > 0,
        draw.hasCurrentLink(in: document, currency: property.currency) else { return nil }
      let assignment = draw.values["milestoneID"]
      if assignment == milestoneID {
        let free = max(0, amount - assigned[draw.id.uuidString, default: 0])
        let reserved = min(free, legacyPaid)
        legacyPaid -= reserved
        guard free > reserved else { return nil }
        return AvailableDraw(draw: draw, loan: loan, available: free - reserved)
      }
      guard assignment?.isEmpty ?? true, let fundingGap, amount <= fundingGap else { return nil }
      return AvailableDraw(draw: draw, loan: loan, available: amount)
    }
  }

  package func prepare(paid: Decimal, funding: Funding, latestDay: String,
    paymentName: String, drawName: String
  ) throws -> Result {
    guard estateDate(day) != nil, day <= latestDay else { throw InputError.paymentDate }
    guard milestone.kind == .milestone, property.entries.contains(milestone),
      let outstanding = installment.outstandingPayment else { throw InputError.openAmount }
    guard paid > 0, paid <= outstanding else { throw InputError.paymentAmount }
    let milestoneID = milestone.id.uuidString
    var updated = property
    var payment = RealEstateEntry(kind: .purchasePayment, name: paymentName, day: day,
      values: ["amount": NSDecimalNumber(decimal: paid).stringValue, "milestoneID": milestoneID])
    let loan: RealEstateEntry?
    let funded: Decimal
    switch funding {
    case .equity:
      loan = nil
      funded = 0
      payment.values["installmentFunding"] = "equity"
    case .direct(let loanID, let amount):
      guard let selected = loans.first(where: { $0.id == loanID }) else { throw InputError.loan }
      guard amount > 0, amount <= paid else { throw InputError.disbursementAmount }
      guard let available = remainingCredit(for: selected) else { throw InputError.creditUnavailable }
      guard amount <= available else { throw InputError.creditExceeded }
      guard let gap = installment.fundingGap, amount <= gap else { throw InputError.installmentFundingExceeded }
      let planned = property.entries.indices.filter { index in
        let entry = property.entries[index]
        return entry.kind == .draw && entry.planned && entry.transactionID == nil && entry.relatedID == loanID
          && entry.values["milestoneID"] == milestoneID && entry.number("amount") == amount
      }
      let match = planned.count == 1 ? planned.first : nil
      var draw = match.map { property.entries[$0] } ?? RealEstateEntry(kind: .draw, name: drawName, day: day,
        values: ["amount": NSDecimalNumber(decimal: amount).stringValue, "milestoneID": milestoneID], relatedID: loanID)
      draw.planned = false
      draw.day = day
      if let match { updated.entries[match] = draw } else { updated.entries.append(draw) }
      Self.link(&payment, to: draw, amount: amount)
      loan = selected
      funded = amount
    case .existing(let drawID):
      guard let selected = existingDraws.first(where: { $0.id == drawID }),
        let index = updated.entries.firstIndex(where: { $0.id == drawID }) else { throw InputError.existingDraw }
      funded = min(paid, selected.available)
      updated.entries[index].values["milestoneID"] = milestoneID
      Self.link(&payment, to: selected.draw, amount: funded)
      loan = selected.loan
    }
    updated.entries.append(payment)
    return Result(property: updated, paid: paid, funded: funded, outstanding: outstanding - paid, loan: loan,
      balance: loan.flatMap { updated.balance(for: $0, at: day, in: document) },
      available: loan.flatMap { updated.remainingCredit(for: $0, through: Self.allRecordings, in: document) })
  }

  private static func link(_ payment: inout RealEstateEntry, to draw: RealEstateEntry, amount: Decimal) {
    payment.values["recordID"] = draw.id.uuidString
    payment.values["fundedAmount"] = NSDecimalNumber(decimal: amount).stringValue
    payment.values["installmentFunding"] = "loan"
  }

  package static func validateLinks(in property: RealEstateProperty) throws {
    let linked = property.entries.filter { $0.kind == .purchasePayment && $0.values["installmentFunding"] == "loan" }
    let draws = property.entries.filter { $0.kind == .draw && !$0.planned }
    var allocated: [UUID: Decimal] = [:]
    for payment in linked {
      guard !payment.planned, let milestone = payment.values["milestoneID"],
        let draw = draws.first(where: { $0.id.uuidString == payment.values["recordID"] }),
        draw.values["milestoneID"] == milestone, draw.day <= payment.day,
        let funded = payment.number("fundedAmount"), funded > 0,
        let paid = payment.number("amount"), funded <= paid,
        let amount = draw.number("amount") else { throw InputError.invalidFundingLink }
      allocated[draw.id, default: 0] += funded
      guard allocated[draw.id, default: 0] <= amount else { throw InputError.invalidFundingLink }
    }
  }
}
