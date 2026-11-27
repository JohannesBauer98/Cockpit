import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package struct PlanMonthDraft: Identifiable {
  package enum BookingDay: Hashable {
    case today, scheduled
  }

  package let id = UUID()
  package let plan: InvestmentPlan
  package let choices: [PlanMonth]
  package let today: String
  package let type: String
  package let portfolioName: String?
  package let accountName: String?
  package let amount: String

  package var selection: PlanMonth
  package var bookingDay: BookingDay = .today
  private let stamp: DocumentStamp

  package init(plan: InvestmentPlan, document: PortfolioDocument, stamp: DocumentStamp, today: Date) throws {
    let calendar = WorkbenchFormat.calendar
    let horizon = calendar.date(byAdding: .month, value: 12, to: today) ?? today
    let through = calendar.dateInterval(of: .month, for: horizon)?.end ?? horizon
    let choices = try planMonthChoices(plan, in: document, through: WorkbenchFormat.iso(through))
    guard let first = choices.first(where: { !$0.isBooked }) else {
      throw ViewInputError(L10n.text("No open investment plan months."))
    }
    let portfolio = document.portfolios.first { $0.id == plan.portfolioId }
    let account = document.accounts.first { $0.id == plan.accountId }
    let reference = document.accounts.first { $0.id == portfolio?.referenceAccountId }

    self.plan = plan
    self.stamp = stamp
    self.today = WorkbenchFormat.iso(today)
    self.choices = choices
    selection = first
    if plan.type == "PURCHASE_OR_DELIVERY" {
      type = L10n.text(account == nil ? "Inbound delivery" : "Buy")
    } else {
      type = planTypes.first { $0.0 == plan.type }?.1 ?? plan.type ?? "—"
    }
    portfolioName = portfolio?.name
    accountName = account?.name
    amount = WorkbenchFormat.money(plan.amount, account?.currency ?? reference?.currency ?? document.baseCurrency)
  }

  package var bookingDate: String { bookingDay == .today ? today : selection.scheduledDate }

  package var todayLabel: String { L10n.text("Today · %@", WorkbenchFormat.dayLabel(today)) }
  package var scheduledLabel: String {
    L10n.text("At scheduled date · %@", WorkbenchFormat.dayLabel(selection.scheduledDate))
  }
  package var usesFutureDate: Bool { bookingDate > today }

  package var earlierOpenNotice: String? {
    let earlier = choices.filter { !$0.isBooked && $0.id < selection.id }
    switch earlier.count {
    case 0: return nil
    case 1: return L10n.text("%@ remains open.", Self.monthLabel(earlier[0].id))
    default: return L10n.text("Earlier open dates remain open.")
    }
  }

  package var successMessage: String {
    L10n.text("%@ booked · %@", Self.monthLabel(selection.id), WorkbenchFormat.dayLabel(bookingDate))
  }

  package static func monthLabel(_ month: String) -> String {
    WorkbenchFormat.day(month + "-01")?.formatted(.dateTime.month(.wide).year()
      .locale(AppLanguage.current.locale)) ?? month
  }

  package static func label(_ choice: PlanMonth) -> String {
    let month = monthLabel(choice.id)
    return choice.isBooked ? L10n.text("%@ · booked", month) : month
  }

  package func apply(to document: inout PortfolioDocument, current: DocumentStamp) throws {
    guard current == stamp, document.plans.first(where: { $0.id == plan.id }) == plan,
      !selection.isBooked, choices.contains(selection)
    else {
      throw ViewInputError(L10n.text("The portfolio or investment plan changed. Reopen this window."))
    }
    try bookPlanMonth(selection, planId: plan.id, bookingDate: bookingDate, in: &document,
      allocateId: { UUID().uuidString })
  }
}
