import AppContracts
import AppPresentation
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
  // The same draft drives the Mac sheet and iPhone single-execution workflow.
  let monthly = InvestmentPlan(id: "monthly", name: "Monthly reserve", accountId: account.id,
    start: "2026-01-15", amount: "42", type: "DEPOSIT")
  let monthDocument = PortfolioDocument(accounts: [account], plans: [monthly])
  let stamp = DocumentStamp(identity: identity, revision: revision)
  let today = WorkbenchFormat.day("2026-01-20")!
  var draft = try PlanMonthDraft(plan: monthly, document: monthDocument, stamp: stamp, today: today)
  try expect(draft.selection.id == "2026-01" && draft.bookingDate == "2026-01-20"
    && draft.earlierOpenNotice == nil && !draft.usesFutureDate,
    "Single execution starts at the earliest open month and defaults to today")
  draft.selection = draft.choices.first(where: { $0.id == "2026-02" })!
  try expect(draft.earlierOpenNotice != nil && draft.bookingDate == "2026-01-20",
    "Selecting a later month leaves the earlier month open and keeps today's booking date")
  draft.bookingDay = .scheduled
  try expect(draft.bookingDate == draft.selection.scheduledDate && draft.usesFutureDate,
    "Scheduled execution uses the selected future date")
  draft.bookingDay = .today
  let march = draft.choices.first(where: { $0.id == "2026-03" })!
  draft.selection = march
  var booked = monthDocument
  try draft.apply(to: &booked, current: stamp)
  try expect(booked.transactions.count == 1 && booked.transactions[0].date == "2026-01-20T00:00"
    && booked.transactions[0].ownerId == account.id && booked.transactions[0].amount == "42"
    && booked.plans[0].manuallyBookedMonths?[booked.transactions[0].id] == "2026-03",
    "Saving a later month today creates one account booking linked to its nominal month")
  let reopened = try PlanMonthDraft(plan: booked.plans[0], document: booked, stamp: stamp, today: today)
  try expect(reopened.selection.id == "2026-01"
    && reopened.choices.first(where: { $0.id == "2026-03" })?.isBooked == true,
    "Reopening preserves earlier open months and marks the manually booked month unavailable")
  for current in [DocumentStamp(identity: UUID(), revision: revision),
                  DocumentStamp(identity: identity, revision: revision + 1)] {
    var unchanged = monthDocument
    let rejected: Void? = try? draft.apply(to: &unchanged, current: current)
    try expect(rejected == nil && unchanged == monthDocument,
      "A switched portfolio or newer revision rejects the month draft without mutation")
  }
  var changedPlan = monthDocument
  changedPlan.plans[0].amount = "43"
  let beforeChangedPlan = changedPlan
  let staleMonth: Void? = try? draft.apply(to: &changedPlan, current: stamp)
  try expect(staleMonth == nil && changedPlan == beforeChangedPlan,
    "A changed plan rejects the old month draft even with the same document stamp")
  let beforeRetry = booked
  let retry: Void? = try? draft.apply(to: &booked, current: stamp)
  try expect(retry == nil && booked == beforeRetry,
    "Retrying a saved month cannot add a duplicate transaction")
  var forged = draft
  var shiftedSchedule = monthly
  shiftedSchedule.start = "2026-01-01"
  let shiftedMonths = try planMonthChoices(shiftedSchedule, in: monthDocument, through: "2026-03-31")
  forged.selection = shiftedMonths.first(where: { $0.id == "2026-03" })!
  var untouched = monthDocument
  let invalidChoice: Void? = try? forged.apply(to: &untouched, current: stamp)
  try expect(invalidChoice == nil && untouched == monthDocument,
    "A month with a forged schedule cannot be saved")
  var missingAccount = monthDocument
  missingAccount.accounts = []
  let beforeMissingAccount = missingAccount
  let missingDestination: Void? = try? draft.apply(to: &missingAccount, current: stamp)
  try expect(missingDestination == nil && missingAccount == beforeMissingAccount,
    "A missing settlement account fails without recording a booked month or transaction")
  var weekly = monthly
  weekly.interval = 101
  let weeklyDocument = PortfolioDocument(accounts: [account], plans: [weekly])
  let weeklyDraft = try? PlanMonthDraft(plan: weekly, document: weeklyDocument, stamp: stamp, today: today)
  try expect(weeklyDraft == nil && weeklyDocument.transactions.isEmpty,
    "Weekly plans cannot open the month-only execution workflow")
  return count
}

struct PlanPreviewChecksScenario: ViewCheckSuite {
  static let name = "session.planpreviewchecks"
  static func run() throws { count += try runPlanPreviewChecks() }
}
