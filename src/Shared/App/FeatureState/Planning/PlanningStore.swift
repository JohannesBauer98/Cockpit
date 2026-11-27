import AppContracts
import Combine
import Foundation
import PortfolioCore

@MainActor package final class PlanningStore: ObservableObject {
  package weak var model: (any DocumentEditing)?
  package init() {}
  private var planClock: Task<Void, Never>?
  private var checkingPortfolio: UUID?
  private static func day(_ value: Date) -> String { ReportDate.day(value) }
  package func startPlanClock() {
    planClock?.cancel()
    planClock = Task { [weak self] in
      var previousDay = Self.day(Date())
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
        let currentDay = Self.day(Date())
        if currentDay != previousDay {
          previousDay = currentDay
          await self?.runDuePlans()
        }
      }
    }
  }
  package func stopPlanClock() {
    planClock?.cancel()
    planClock = nil
  }
  package func runDuePlans() async {
    guard let model, model.databaseReady, !Task.isCancelled else { return }
    let expected = DocumentStamp(model)
    guard checkingPortfolio != expected.identity else { return }
    checkingPortfolio = expected.identity
    defer { if checkingPortfolio == expected.identity { checkingPortfolio = nil } }
    let document = model.document
    var updated = document
    let today = Self.day(Date())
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
      guard await model.saveDocumentInBackground(
        updated, description: "\(added) fällige Sparplanausführungen erzeugt",
        statusMessage: L10n.text(
          "Scheduled investment plan transactions created: %@", String(added)), expected: expected)
      else { return }
    }
    if model.documentIdentity == expected.identity, !failures.isEmpty {
      model.error = failures.joined(separator: "\n")
    }
  }
}
