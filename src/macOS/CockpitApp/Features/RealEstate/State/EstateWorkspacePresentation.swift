import AppPresentation
import Foundation
import PortfolioCore

package enum EstateJournalFilter: Hashable, Sendable {
  case all, operating, receipts(Set<UUID>)

  package func includes(_ entry: RealEstateEntry) -> Bool {
    switch self {
    case .all: true
    case .operating: entry.isRecordedOperatingPayment
    case .receipts(let ids): ids.contains(entry.id) && entry.kind == .rent && !entry.planned
    }
  }
}

package struct EstateWorkspaceSelection {
  package var propertyID: UUID?
  package var journalDates: ClosedRange<Date>?
  var journalFilter: EstateJournalFilter = .all
  var journalSearch = ""

  package init(propertyID: UUID? = nil) {
    self.propertyID = propertyID
  }

  package mutating func openJournal(bucket: String, through day: String, from firstDay: String? = nil) {
    let components = bucket.count == 4 ? DateComponents(year: 1) : DateComponents(month: 1)
    let bucketStart = bucket.count == 4 ? bucket + "-01-01" : bucket + "-01"
    guard [4, 7].contains(bucket.count), let start = WorkbenchFormat.day(bucketStart),
      WorkbenchFormat.iso(start) == bucketStart, let cutoff = WorkbenchFormat.day(day), start <= cutoff,
      let next = WorkbenchFormat.calendar.date(byAdding: components, to: start),
      let end = WorkbenchFormat.calendar.date(byAdding: .day, value: -1, to: next)
    else { journalDates = nil; return }
    let first = max(start, firstDay.flatMap(WorkbenchFormat.day) ?? start)
    let last = min(end, cutoff)
    journalDates = first <= last ? first...last : nil
  }

  package static func constructionProjects(_ properties: [RealEstateProperty]) -> [RealEstateProperty] {
    properties.filter { $0.status == .planning || $0.entries.contains {
      [.milestone, .constructionInterest, .purchasePayment].contains($0.kind)
    } }
  }

  package static func cashPeriod(selected: String?, available: Set<String>) -> String? {
    selected.flatMap { available.contains($0) ? $0 : nil } ?? available.max()
  }

  package static func cashPeriods(from first: String, through last: String, yearly: Bool) -> [String] {
    let length = yearly ? 4 : 7
    let suffix = yearly ? "-01-01" : "-01"
    let step: Calendar.Component = yearly ? .year : .month
    guard first <= last, var date = WorkbenchFormat.day(String(first.prefix(length)) + suffix),
      let end = WorkbenchFormat.day(String(last.prefix(length)) + suffix) else { return [] }
    var periods: [String] = []
    while date <= end {
      periods.append(String(WorkbenchFormat.iso(date).prefix(length)))
      guard let next = WorkbenchFormat.calendar.date(byAdding: step, value: 1, to: date), next > date else { break }
      date = next
    }
    return periods
  }
}

package struct EstateUnitUsage: Sendable {
  package let active: Int
  package let rented: Int
  package let vacant: Int
  package let ownerUsed: Int
  package let planned: Int

  package init(property: RealEstateProperty, units: [RealEstateEntry], at day: String) {
    let available = units.filter { !$0.planned && $0.day <= day }
    let use = available.map { property.unitUse($0, at: day) }
    active = property.belongsToHoldings(at: day) ? available.count : 0
    rented = active > 0 ? use.filter { $0 == "rented" }.count : 0
    vacant = active > 0 ? use.filter { $0 == "vacant" }.count : 0
    ownerUsed = active > 0 ? use.filter { $0 == "owner" }.count : 0
    planned = units.filter { $0.planned || $0.day > day }.count
  }
}

package struct EstateValuationChange: Sendable {
  package let entry: RealEstateEntry
  package let property: RealEstateProperty
  package let delta: Decimal?

  package static func hasComparableHistory(_ properties: [RealEstateProperty], from start: String, through end: String) -> Bool {
    properties.contains { property in
      let dates = Set(property.confirmed(.valuation, through: end).filter { $0.number("amount") != nil }.map(\.day))
      return dates.count > 1 && (dates.max().map { $0 >= start } ?? false)
    }
  }

  package init?(properties: [RealEstateProperty], through day: String) {
    let entries = properties.flatMap { property in
      property.confirmed(.valuation, through: day).map { (property, $0) }
    }.sorted { ($0.1.day, $0.1.id.uuidString) > ($1.1.day, $1.1.id.uuidString) }
    guard let (property, entry) = entries.first else { return nil }
    self.entry = entry
    self.property = property
    let prior = entries.first { $0.0.id == property.id && $0.1.day < entry.day }?.1
    delta = entry.number("amount").flatMap { amount in prior?.number("amount").map { amount - $0 } }
  }
}

package struct EstateValuationGroups {
  package let holdings: [RealEstateProperty]
  package let construction: [RealEstateProperty]
  package let latestHolding: EstateValuationChange?
  package let latestConstruction: EstateValuationChange?

  package init(_ properties: [RealEstateProperty], at day: String) {
    holdings = properties.filter { $0.belongsToHoldings(at: day) }
    construction = properties.filter { $0.isBeforeHandover(at: day) }
    latestHolding = EstateValuationChange(properties: holdings, through: day)
    latestConstruction = EstateValuationChange(properties: construction, through: day)
  }
}
