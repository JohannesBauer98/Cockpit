import Foundation

package enum ReportPeriod: String, CaseIterable, Identifiable {
  case month, quarter, halfYear, yearToDate, year, all, custom
  package static let defaultReportingPeriod: Self = .year
  package static let reportingChoices: [Self] = [.month, .quarter, .yearToDate, .year, .all, .custom]
  package static let quoteChoices: [Self] = [.month, .quarter, .halfYear, .yearToDate, .year, .all, .custom]
  package var id: String { rawValue }
  package var title: String {
    switch self {
    case .month: L10n.text("1 month")
    case .quarter: L10n.text("3 months")
    case .halfYear: L10n.text("6 months")
    case .yearToDate: L10n.text("Year to date")
    case .year: L10n.text("1 year")
    case .all: L10n.text("All Time", key: "period.all")
    case .custom: L10n.text("Custom period")
    }
  }
  package var shortTitle: String {
    switch self {
    case .month: L10n.text("1M")
    case .quarter: L10n.text("3M")
    case .halfYear: L10n.text("6 mo.")
    case .yearToDate: L10n.text("YTD")
    case .year: L10n.text("1Y")
    case .all: L10n.text("All")
    case .custom: L10n.text("Custom")
    }
  }
  package func startDate(ending date: Date) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    switch self {
    case .month: return calendar.date(byAdding: .month, value: -1, to: date)
    case .quarter: return calendar.date(byAdding: .month, value: -3, to: date)
    case .halfYear: return calendar.date(byAdding: .month, value: -6, to: date)
    case .year: return calendar.date(byAdding: .year, value: -1, to: date)
    case .yearToDate:
      return calendar.date(
        byAdding: .day, value: -1,
        to: calendar.date(from: calendar.dateComponents([.year], from: date))!)
    case .all: return nil
    case .custom: return nil
    }
  }
}
