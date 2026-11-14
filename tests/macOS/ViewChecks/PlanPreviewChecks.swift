import PlanningState
import ReferenceCases
@testable import CockpitApp
import Foundation
import PortfolioCore

@MainActor func runPlanPreviewChecks() throws -> Int {
  struct ScheduleGolden: Decodable {
    struct Case: Decodable { let start: String; let last: String; let interval: Int; let next: String }
    let cases: [Case]
  }
  struct CalendarGolden: Decodable {
    struct Case: Decodable { let calendar: String; let start: String; let next: String }
    let cases: Case
  }
  let calendar = try JSONDecoder().decode(CalendarGolden.self, from: Data(contentsOf: ReferenceCase(id: "planning/plan-preview-calendar").file("oracle/plan-preview-calendar"))).cases
  let stock = Security(id: "s", name: "Aktie", currency: "EUR", calendar: calendar.calendar, prices: [Price(date: "2025-07-03", value: "10")])
  let account = Account(id: "a", name: "Konto", currency: "EUR")
  let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: account.id)
  let plan = InvestmentPlan(id: "plan", name: "Sparplan", securityId: stock.id, portfolioId: portfolio.id, accountId: account.id, start: calendar.start, amount: "100", type: "PURCHASE_OR_DELIVERY")
  let document = PortfolioDocument(securities: [stock], accounts: [account], portfolios: [portfolio], plans: [plan])
  let identity = UUID(), revision: Int64 = 7
  let preview = try PlanPreviewSnapshot.create(document: document, identity: identity, revision: revision, planId: plan.id, until: calendar.next)
  var count = 0
  func expect(_ value: @autoclosure () throws -> Bool, _ label: String) throws {
    guard try value() else { throw CheckFailure(description: label) }
    count += 1
  }
  try expect(preview.dates == [calendar.next], "NYSE holiday preview matches actual PP date")
  var counter = 0
  let generated = try generatePlanTransactions(document, planId: plan.id, until: calendar.next) { counter += 1; return "generated-\(counter)" }
  try expect(generated.dates == preview.dates, "Preview and generated transactions use identical calendar")
  var committed = document
  try preview.apply(to: &committed, requireTransactions: true)
  let linked = committed.transactions.filter { $0.ownerType == "portfolio" }
  try expect(committed.plans[0].transactionIds == linked.map(\.id) && linked.count == 1
    && committed.transactions.count == 2, "The reviewed run saves both legs and links the purchase to the plan")
  let priorRun = committed
  var rejected = false
  do { try preview.apply(to: &committed, requireTransactions: true) } catch { rejected = true }
  try expect(rejected && committed == priorRun, "The same reviewed run cannot create duplicate transactions")
  try expect(preview.isCurrent(document: document, identity: identity, revision: revision, databaseReady: true), "Fresh preview remains valid")
  try expect(!preview.isCurrent(document: document, identity: UUID(), revision: revision, databaseReady: true), "Other project identity rejected")
  try expect(!preview.isCurrent(document: document, identity: identity, revision: revision + 1, databaseReady: true), "Changed database revision rejected")
  try expect(!preview.isCurrent(document: document, identity: identity, revision: revision, databaseReady: false), "Unavailable database rejected")
  var changed = document; changed.plans[0].amount = "101"
  try expect(!preview.isCurrent(document: changed, identity: identity, revision: revision, databaseReady: true), "Changed amount with same dates rejected")
  changed = document; changed.securities[0].calendar = "default"
  try expect(!preview.isCurrent(document: changed, identity: identity, revision: revision, databaseReady: true), "Changed security calendar rejected")
  changed = document; changed.securities[0].prices[0].value = "11"
  try expect(!preview.isCurrent(document: changed, identity: identity, revision: revision, databaseReady: true), "Changed security price rejected")
  changed = document; changed.securities = []
  try expect(!preview.isCurrent(document: changed, identity: identity, revision: revision, databaseReady: true), "Removed security rejected")
  var missing = false
  do { _ = try PlanPreviewSnapshot.create(document: changed, identity: identity, revision: revision, planId: plan.id, until: calendar.next) } catch { missing = true }
  try expect(missing, "Missing plan security cannot produce preview")
  let schedule = try JSONDecoder().decode(ScheduleGolden.self, from: Data(contentsOf: ReferenceCase(id: "planning/plan-preview-schedule").file("oracle/plan-preview-schedule")))
  for row in schedule.cases {
    let previous = Transaction(id: "last", ownerType: "account", ownerId: "a", type: "DEPOSIT", date: row.last, amount: "100", currency: "EUR", shares: "0")
    let testPlan = InvestmentPlan(id: "test", name: "Plan", start: row.start, interval: row.interval, amount: "100", transactionIds: [previous.id])
    let testDocument = PortfolioDocument(transactions: [previous], plans: [testPlan])
    let actual = try PlanPreviewSnapshot.create(document: testDocument, identity: identity, revision: revision, planId: testPlan.id, until: row.next)
    try expect(actual.dates.first == row.next, "PP next-plan date \(row.start) / \(row.interval) / \(row.last)")
  }
  return count
}

struct PlanPreviewChecksScenario: ViewCheckSuite {
  static let name = "session.planpreviewchecks"
  static func run() throws { count += try runPlanPreviewChecks() }
}
