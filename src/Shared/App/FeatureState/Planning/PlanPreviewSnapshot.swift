import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

/// Binds reviewed dates to the exact project, revision, plan and security used.
package struct PlanPreviewSnapshot {
  package let identity: UUID
  package let revision: Int64
  package let plan: InvestmentPlan
  package let security: Security?
  package let until: String
  package let dates: [String]

  package static func create(
    document: PortfolioDocument, identity: UUID, revision: Int64,
    planId: String, until: String
  ) throws -> Self {
    guard let plan = document.plans.first(where: { $0.id == planId }) else {
      throw ViewInputError(L10n.text("The investment plan is missing."))
    }
    let security = plan.securityId.flatMap { id in document.securities.first { $0.id == id } }
    if plan.securityId != nil && security == nil {
      throw ViewInputError(L10n.text("The investment plan’s security is missing."))
    }
    let calendar = security?.calendar.flatMap { $0.isEmpty ? nil : $0 } ?? "default"
    let dates = try schedulePlan(
      plan, transactions: document.transactions, until: until, calendar: calendar)
    return Self(
      identity: identity, revision: revision, plan: plan, security: security, until: until,
      dates: dates)
  }

  package func isCurrent(
    document: PortfolioDocument, identity: UUID, revision: Int64, databaseReady: Bool
  ) -> Bool {
    guard databaseReady, identity == self.identity, revision == self.revision,
      document.plans.first(where: { $0.id == plan.id }) == plan
    else { return false }
    let currentSecurity = plan.securityId.flatMap { id in document.securities.first { $0.id == id }
    }
    return currentSecurity == security
  }

  /// Apply the exact dates the user reviewed. The caller checks the document stamp at commit time.
  package func apply(to document: inout PortfolioDocument, requireTransactions: Bool = false) throws {
    guard let index = document.plans.firstIndex(where: { $0.id == plan.id }) else {
      throw ViewInputError(L10n.text("The investment plan is missing."))
    }
    let result = try generatePlanTransactions(document, planId: plan.id, until: until,
      allocateId: { UUID().uuidString })
    guard result.dates == dates, !requireTransactions || !result.transactions.isEmpty else {
      throw ViewInputError(L10n.text("The due dates changed. Check them again."))
    }
    document.transactions.append(contentsOf: result.transactions)
    document.plans[index].transactionIds = result.planTransactionIds
  }

  package init(
    identity: UUID, revision: Int64, plan: InvestmentPlan, security: Security? = nil, until: String,
    dates: [String]
  ) {
    self.identity = identity
    self.revision = revision
    self.plan = plan
    self.security = security
    self.until = until
    self.dates = dates
  }
}
