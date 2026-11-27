import Foundation

package struct RealEstateConstructionInstallment: Sendable {
  package let expected: Decimal?
  package let paid: Decimal?
  package let disbursed: Decimal?

  package var outstandingPayment: Decimal? {
    expected.flatMap { expected in paid.map { max(0, expected - $0) } }
  }

  package var fundingGap: Decimal? {
    expected.flatMap { expected in disbursed.map { max(0, expected - $0) } }
  }

  package init(milestone: RealEstateEntry, property: RealEstateProperty, through day: String, in document: PortfolioDocument,
    includeRecordingsThrough recordedDay: String? = nil
  ) {
    let acquisitions = property.entries.filter { $0.kind == .acquisition }
    let purchase = property.confirmed(.acquisition, through: day).last ?? acquisitions.first(where: \.planned)
    expected = milestone.installmentAmount(purchasePrice: purchase?.number("amount"))
    func total(_ kind: RealEstateKind) -> Decimal? {
      let entries = property.confirmed(kind, through: recordedDay ?? day)
        .filter { $0.values["milestoneID"] == milestone.id.uuidString }
      let amounts = entries.compactMap { entry -> Decimal? in
        guard entry.hasCurrentLink(in: document, currency: property.currency) else { return nil }
        return entry.number("amount")
      }
      return amounts.count == entries.count ? amounts.reduce(0, +) : nil
    }
    paid = total(.purchasePayment)
    disbursed = total(.draw)
  }
}

extension RealEstateEntry {
  package static func planningMilestones(in entries: [Self]) -> [Self] {
    let milestones = entries.filter { $0.kind == .milestone }
    let plannedKeys = Set(milestones.filter(\.planned).compactMap { $0.values["workbookKey"] })
    return milestones.filter { $0.planned || $0.values["workbookKey"].map(plannedKeys.contains) != true }
  }

  package func installmentAmount(purchasePrice: Decimal?) -> Decimal? {
    number("rate").flatMap { rate in purchasePrice.map { estateRound($0 * rate / 100) } } ?? number("amount")
  }
}
