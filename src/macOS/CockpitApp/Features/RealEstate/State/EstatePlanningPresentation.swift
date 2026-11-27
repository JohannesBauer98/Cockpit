import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum EstateCashBasis: CaseIterable {
  case before, after, compare

  var title: String {
    switch self {
    case .before: L10n.text("Before taxes")
    case .after: L10n.text("After estimated taxes")
    case .compare: L10n.text("Comparison")
    }
  }

  var series: [String] { values(before: nil, after: nil).map(\.0) }

  package func values(before: Decimal?, after: Decimal?) -> [(String, Decimal?)] {
    let first = (L10n.text("Cash flow before tax"), before)
    let second = (L10n.text("After estimated taxes"), after)
    switch self {
    case .before: return [first]
    case .after: return [second]
    case .compare: return [first, second]
    }
  }

  func isMissing(before: Decimal?, after: Decimal?) -> Bool {
    values(before: before, after: after).contains { $0.1 == nil }
  }
}

func estateMonthLabel(_ end: String) -> String {
  WorkbenchFormat.day(end)?.formatted(.dateTime.month(.wide).locale(AppLanguage.current.locale)) ?? end
}

extension RealEstateProperty {
  package func withIllustrativeTax(at day: String) -> Self {
    var property = withNativePlanningInputs
    let acquisition = property.entries.first { $0.kind == .acquisition }
    let dwelling = acquisition?.number("unitPrice") ?? acquisition?.number("amount") ?? 0
    let share = acquisition?.number("buildingShare") ?? 80
    let start = property.handoverDay ?? property.plannedConstructionEnd ?? acquisition?.day ?? day
    property.entries.removeAll { $0.kind == .tax }
    var values = ["depreciationBasis": NSDecimalNumber(decimal: dwelling * share / 100).stringValue,
      "depreciationMode": "linear", "depreciationRate": "3", "rate": "35", "taxReviewed": "yes",
      "taxMonth": "7", "depreciationStart": start, "nativeInputs": "yes"]
    if let parking = acquisition?.number("parkingPrice") {
      values["parkingBasis"] = NSDecimalNumber(decimal: parking).stringValue
      values["parkingAfARate"] = "5"
    }
    property.entries.append(.init(kind: .tax, name: L10n.text("Example tax calculation"), day: day, planned: true, values: values))
    return property
  }
}
