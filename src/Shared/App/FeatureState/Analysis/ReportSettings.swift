import AppContracts
import Combine
import Foundation
import PortfolioCore

@MainActor package final class ReportSettings: ObservableObject {
  package enum Policy { case desktop, phone }
  package var didChange: () -> Void = {}
  private let policy: Policy
  private let preferences: UserDefaults?
  @Published package var valuationDate: Date {
    didSet {
      if customStartDate > valuationDate { customStartDate = valuationDate }
      saveCustomPeriod()
      didChange()
    }
  }
  @Published package var customStartDate: Date {
    didSet {
      if policy == .desktop || period == .custom { saveCustomPeriod(); didChange() }
    }
  }
  @Published package var period: ReportPeriod {
    didSet {
      if policy == .phone { preferences?.set(period.rawValue, forKey: "phone.report.period") }
      saveCustomPeriod()
      didChange()
    }
  }
  @Published package var reportScopeSelection: ReportScopeSelection = .client { didSet { didChange() } }
  @Published package var costMethod: String {
    didSet {
      if policy == .desktop { preferences?.set(costMethod, forKey: "costMethod") }
      didChange()
    }
  }

  package init(policy: Policy = .desktop, preferences: UserDefaults? = .standard, today: Date = Date()) {
    self.policy = policy
    self.preferences = preferences
    let saved = policy == .phone
      ? preferences?.string(forKey: "phone.report.period").flatMap(ReportPeriod.init(rawValue:)) ?? .defaultReportingPeriod
      : .defaultReportingPeriod
    let end = policy == .phone && saved == .custom
      ? preferences?.object(forKey: "phone.report.customEnd") as? Date ?? today : today
    let start: Date
    if policy == .phone {
      let savedStart = saved == .custom ? preferences?.object(forKey: "phone.report.customStart") as? Date : nil
      start = savedStart ?? Calendar.current.date(byAdding: .year, value: -1, to: end) ?? end
    } else {
      start = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: today)) ?? today
    }
    period = saved
    valuationDate = end
    customStartDate = min(start, end)
    costMethod = policy == .desktop ? preferences?.string(forKey: "costMethod") ?? "fifo" : "fifo"
  }

  private func saveCustomPeriod() {
    guard policy == .phone, period == .custom else { return }
    preferences?.set(min(customStartDate, valuationDate), forKey: "phone.report.customStart")
    preferences?.set(valuationDate, forKey: "phone.report.customEnd")
  }

  package var options: OverviewOptions {
    let start: Date?
    if period == .custom {
      // Preserve main's preceding-close baseline in both existing platform workflows.
      var calendar = policy == .desktop ? Calendar.current : Calendar(identifier: .gregorian)
      calendar.timeZone = .current
      start = calendar.date(byAdding: .day, value: -1, to: customStartDate)
    } else {
      start = period.startDate(ending: valuationDate)
    }
    return OverviewOptions(date: ReportDate.day(valuationDate), from: start.map(ReportDate.day),
      costMethod: costMethod)
  }
}
