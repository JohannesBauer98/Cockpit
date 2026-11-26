import Foundation

package struct RealEstateClosingReview: Sendable {
  package let emptyMonths: [String]
  package let brokenLinks: [RealEstateEntry]
  package let unpaidRents: Int

  package init(property: RealEstateProperty, from firstDay: String, through cutoff: String, in document: PortfolioDocument) {
    let start = max(firstDay, property.planningClosedThrough.flatMap(estateNextDay) ?? firstDay)
    let postings = RealEstatePlanActual.postings(property: property, from: start, through: cutoff)
    let payments = postings + property.confirmed(.taxPayment, through: cutoff).filter { $0.day >= start }
    brokenLinks = payments.filter { !$0.hasCurrentLink(in: document, currency: property.currency) }
    let monthsWithPostings = Set(postings.map { String($0.day.prefix(7)) })
    var empty: [String] = []
    var unpaid = 0
    var month = String(start.prefix(7)) + "-01"
    while month <= cutoff, let date = estateDate(month),
      let next = estateCalendar.date(byAdding: .month, value: 1, to: date) {
      let period = String(month.prefix(7))
      if !monthsWithPostings.contains(period) { empty.append(period) }
      unpaid += RealEstateRentPosition.monthly(period, through: cutoff, property: property, in: document)
        .filter { $0.dueOn <= cutoff && ($0.remaining == nil || ($0.remaining ?? 0) > 0) }.count
      if Task.isCancelled { break }
      month = estateDay(next)
    }
    emptyMonths = empty
    unpaidRents = unpaid
  }
}
