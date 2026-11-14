import AppContracts
import AppInterface
import AppKit
import Combine
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import UniformTypeIdentifiers

@MainActor final class ReportSettings: ObservableObject {
  weak var model: FeatureModel?
  @Published var valuationDate = Date() {
    didSet {
      if customStartDate > valuationDate { customStartDate = valuationDate }
      refresh()
    }
  }
  @Published var customStartDate = Calendar.current.date(
    from: Calendar.current.dateComponents([.year], from: Date()))!
  {
    didSet { refresh() }
  }
  @Published var period: ReportPeriod = .defaultReportingPeriod { didSet { refresh() } }
  @Published var reportScopeSelection: ReportScopeSelection = .client { didSet { refresh() } }
  @Published var costMethod = UserDefaults.standard.string(forKey: "costMethod") ?? "fifo" {
    didSet {
      UserDefaults.standard.set(costMethod, forKey: "costMethod")
      refresh()
    }
  }
  var options: OverviewOptions {
    let start =
      period == .custom
      ? Calendar.current.date(byAdding: .day, value: -1, to: customStartDate)
      : period.startDate(ending: valuationDate)
    return OverviewOptions(
      date: Self.day(valuationDate), from: start.map(Self.day),
      costMethod: costMethod)
  }
  private var document: PortfolioDocument {
    get { model?.document ?? PortfolioDocument() }
    set { model?.document = newValue }
  }
  func refresh() { model?.refresh() }

  static func day(_ value: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: value)
  }
}
