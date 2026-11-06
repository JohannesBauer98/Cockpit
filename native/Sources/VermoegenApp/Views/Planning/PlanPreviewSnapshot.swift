import Foundation
import PortfolioCore

/// Binds reviewed dates to the exact project, revision, plan and security used.
struct PlanPreviewSnapshot {
  let identity: UUID
  let revision: Int64
  let plan: InvestmentPlan
  let security: Security?
  let until: String
  let dates: [String]

  static func create(document: PortfolioDocument, identity: UUID, revision: Int64,
                     planId: String, until: String) throws -> Self {
    guard let plan = document.plans.first(where: { $0.id == planId }) else {
      throw ViewInputError(L10n.text("The investment plan is missing."))
    }
    let security = plan.securityId.flatMap { id in document.securities.first { $0.id == id } }
    if plan.securityId != nil && security == nil {
      throw ViewInputError(L10n.text("The investment plan’s security is missing."))
    }
    let calendar = security?.calendar.flatMap { $0.isEmpty ? nil : $0 } ?? "default"
    let dates = try schedulePlan(plan, transactions: document.transactions, until: until, calendar: calendar)
    return Self(identity: identity, revision: revision, plan: plan, security: security, until: until, dates: dates)
  }

  func isCurrent(document: PortfolioDocument, identity: UUID, revision: Int64, databaseReady: Bool) -> Bool {
    guard databaseReady, identity == self.identity, revision == self.revision,
      document.plans.first(where: { $0.id == plan.id }) == plan else { return false }
    let currentSecurity = plan.securityId.flatMap { id in document.securities.first { $0.id == id } }
    return currentSecurity == security
  }
}

