import Foundation

/// The four columns of the LUMA9 annual depreciation schedule. Its full-year comparison
/// uses the opening regular carrying amount for declining depreciation, independently of §7b.
package enum RealEstateWorkbookDepreciation: String, CaseIterable, Sendable {
  case linear3, declining5, linear3Special, declining5Special

  package var declining: Bool { self == .declining5 || self == .declining5Special }
  package var special: Bool { self == .linear3Special || self == .declining5Special }
  package var rate: Decimal { declining ? 5 : 3 }
  package static let parkingRate: Decimal = 2
  package static let specialRate: Decimal = 5
  package static let specialYears = 4
  package static let basisLimit: Decimal = 4000
  package static let costLimit: Decimal = 5200

  package static func specialBasis(building: Decimal?, area: Decimal?) -> Decimal? {
    guard let building, let area, area > 0 else { return nil }
    return min(building, area * basisLimit)
  }

  package struct Amounts {
    package let building: Decimal
    package let parking: Decimal
    package let special: Decimal?
    package var total: Decimal? { special.map { estateRound(building + parking + $0) } }
  }

  package func annual(_ entry: RealEstateEntry, offset: Int) -> Amounts? {
    guard (0..<30).contains(offset), let basis = entry.number("depreciationBasis") else { return nil }
    let regularBase = declining ? basis * pow((100 - rate) / 100, offset) : basis
    let supplement: Decimal? = special && offset < Self.specialYears
      ? Self.specialBasis(building: basis, area: entry.number("depreciationArea")).map { $0 * Self.specialRate / 100 } : 0
    return Amounts(building: regularBase * rate / 100,
      parking: (entry.number("parkingBasis") ?? 0) * Self.parkingRate / 100, special: supplement)
  }

  /// Materialize the terms used by existing tax and monthly cash-flow reports.
  package func apply(to entry: inout RealEstateEntry) {
    entry.values["depreciationMode"] = rawValue
    entry.values["depreciationRate"] = NSDecimalNumber(decimal: rate).stringValue
    entry.values["parkingAfARate"] = entry.number("parkingBasis") == nil ? nil : "2"
    let basis = Self.specialBasis(building: entry.number("depreciationBasis"), area: entry.number("depreciationArea"))
    entry.values["specialBasis"] = special ? basis.map { NSDecimalNumber(decimal: $0).stringValue } : nil
    entry.values["specialRate"] = special ? "5" : nil
    entry.values["specialYears"] = special ? "4" : nil
  }
}

extension RealEstateEntry {
  package var workbookDepreciation: RealEstateWorkbookDepreciation? {
    values["depreciationMode"].flatMap(RealEstateWorkbookDepreciation.init(rawValue:))
  }
}
