import AppContracts
import Combine
import Foundation
import PortfolioCore

@MainActor package final class PlanningStore: ObservableObject {
  package weak var model: (any DocumentEditing)?
  private let now: () -> Date
  package init(now: @escaping () -> Date = { Date() }) { self.now = now }
  private var planClock: Task<Void, Never>?
  private var databaseReady: Bool {
    model?.databaseReady ?? false
  }
  private var document: PortfolioDocument {
    model?.document ?? PortfolioDocument()
  }
  private var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  @discardableResult package func saveDocument(
    _ updated: PortfolioDocument, description: String = "Änderung", statusMessage: String? = nil
  ) -> Bool {
    model?.saveDocument(updated, description: description, statusMessage: statusMessage) ?? false
  }
  private static func day(_ value: Date) -> String { ReportDate.day(value) }
  package func startPlanClock() {
    planClock?.cancel()
    planClock = Task { [weak self] in
      guard let now = self?.now else { return }
      var previousDay = Self.day(now())
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
        let currentDay = Self.day(now())
        if currentDay != previousDay {
          previousDay = currentDay
          self?.runDuePlans()
        }
      }
    }
  }
  package func stopPlanClock() {
    planClock?.cancel()
    planClock = nil
  }
  package func runDuePlans() {
    guard databaseReady else { return }
    var updated = document
    let today = Self.day(now())
    var added = 0
    var failures: [String] = []
    for plan in document.plans where plan.autoGenerate {
      do {
        let generated = try generatePlanTransactions(
          updated, planId: plan.id, until: today, allocateId: { UUID().uuidString })
        if !generated.transactions.isEmpty,
          let index = updated.plans.firstIndex(where: { $0.id == plan.id })
        {
          updated.transactions += generated.transactions
          updated.plans[index].transactionIds = generated.planTransactionIds
          added += generated.dates.count
        }
      } catch { failures.append("\(plan.name): \(error.localizedDescription)") }
    }
    if added > 0 {
      saveDocument(
        updated, description: "\(added) fällige Sparplanausführungen erzeugt",
        statusMessage: L10n.text(
          "Scheduled investment plan transactions created: %@", String(added)))
    }
    if !failures.isEmpty { error = failures.joined(separator: "\n") }
  }
}
