@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkSecurityPlanLaunch() throws {
  let preferred = Security(id: UUID().uuidString, name: "Wertpapier", currency: "EUR")
  let sameName = Security(id: UUID().uuidString, name: preferred.name, currency: "EUR")
  let account = Account(id: UUID().uuidString, name: "Konto", currency: "EUR")
  let portfolio = Portfolio(
    id: UUID().uuidString, name: "Depot", referenceAccountId: account.id)
  let document = PortfolioDocument(
    securities: [sameName, preferred], accounts: [account], portfolios: [portfolio])
  let project = UUID()
  let launch = SecurityPlanLaunch(securityId: preferred.id, project: project)
  guard let selected = launch.security(in: document, project: project) else {
    throw CheckFailure(description: "Preselected security is missing")
  }
  try require(
    selected == preferred && document.plans.isEmpty && document.transactions.isEmpty,
    "Opening or discarding a draft identifies the security by ID and creates no transaction or plan")
  let plan = InvestmentPlan(
    id: UUID().uuidString, name: "Sparplan", securityId: selected.id, portfolioId: portfolio.id,
    accountId: account.id, start: "2025-01-07T00:00", amount: "25", type: "PURCHASE_OR_DELIVERY")
  var wrongProject = document
  let wrongProjectResult: Void? = try? applyInvestmentPlanDraft(
    plan, launch: launch, project: UUID(), to: &wrongProject)
  var removed = document
  removed.securities.removeLast()
  let removedResult: Void? = try? applyInvestmentPlanDraft(
    plan, launch: launch, project: project, to: &removed)
  try require(
    wrongProjectResult == nil && wrongProject == document && removedResult == nil
      && removed.plans.isEmpty && launch.security(in: removed, project: project) == nil,
    "Saving the investment plan draft fails after switching projects or removing the security")
  var stored = document
  try applyInvestmentPlanDraft(plan, launch: launch, project: project, to: &stored)
  let duplicateResult: Void? = try? applyInvestmentPlanDraft(
    plan, launch: launch, project: project, to: &stored)
  let reloaded = try parsePortfolioXML(exportPortfolioXML(stored))
  let saved = reloaded.plans.first
  try require(
    duplicateResult == nil && stored.plans.first?.id == plan.id && reloaded.plans.count == 1
      && saved?.sourcePath != nil && saved?.name == plan.name && saved?.amount == plan.amount
      && saved?.securityId == preferred.id && saved?.portfolioId == portfolio.id
      && saved?.accountId == account.id && saved?.transactionIds == []
      && reloaded.transactions.isEmpty,
    "Creating an investment plan writes one plan with security, portfolio, and account references to PP XML")
}

struct CheckSecurityPlanLaunchScenario: ViewCheckSuite {
  static let name = "securities.securityplanlaunch"
  static func run() throws { try checkSecurityPlanLaunch() }
}
