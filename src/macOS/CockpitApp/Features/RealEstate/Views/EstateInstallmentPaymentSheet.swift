import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateInstallmentPaymentSheet: View {
  let property: RealEstateProperty
  let milestone: RealEstateEntry
  let document: PortfolioDocument
  let latestDate: Date
  let save: (RealEstateProperty) async throws -> Bool

  @State private var date: Date
  @State private var amount: String
  @State private var drawAmount: String?
  @State private var route: Route
  @State private var loanID: UUID?
  @State private var drawID: UUID?
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden

  private enum Route: Hashable { case direct, equity, existing }
  private typealias Payment = RealEstateInstallmentPayment

  init(property: RealEstateProperty, milestone: RealEstateEntry, document: PortfolioDocument,
    date: Date, latestDate: Date, selectedLoanID: UUID? = nil,
    save: @escaping (RealEstateProperty) async throws -> Bool
  ) {
    self.property = property
    self.milestone = milestone
    self.document = document
    self.latestDate = latestDate
    self.save = save
    let date = min(date, latestDate)
    let payment = Payment(property: property, milestone: milestone, document: document, day: WorkbenchFormat.iso(date))
    let outstanding = payment.installment.outstandingPayment
    let loans = payment.loans
    let assigned = payment.existingDraws.filter { $0.draw.values["milestoneID"] == milestone.id.uuidString }
    _date = State(initialValue: date)
    _amount = State(initialValue: outstanding.map {
      $0.formatted(.number.precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
    } ?? "")
    let hasDirectFunding = !loans.isEmpty && (payment.installment.fundingGap ?? 0) > 0
    _route = State(initialValue: !assigned.isEmpty ? .existing : hasDirectFunding ? .direct : .equity)
    _drawID = State(initialValue: assigned.count == 1 ? assigned.first?.id : nil)
    _loanID = State(initialValue: selectedLoanID ?? (loans.count == 1 ? loans.first?.id : nil))
  }

  var body: some View {
    let payment = Payment(property: property, milestone: milestone, document: document, day: WorkbenchFormat.iso(date))
    let loans = payment.loans
    let availableDraws = route == .equity ? [] : payment.existingDraws
    let loan = loanID == nil && loans.count == 1 ? loans.first : loans.first { $0.id == loanID }
    let draw = drawID == nil && availableDraws.count == 1
      ? availableDraws.first : availableDraws.first { $0.id == drawID }
    let outstanding = payment.installment.outstandingPayment
    let parsed = Result { try paidAmount() }
    let calculation: Result<Payment.Result, Error> = (outstanding ?? 0) > 0
      ? parsed.flatMap { paid in Result { try preview(payment, paid: paid, loan: loan, draw: draw) } }
      : .failure(Payment.InputError.openAmount)
    let result = try? calculation.get()
    let validation = saving ? L10n.text("Saving…") : validationMessage(calculation)
    return BookingEditorLayout(title: L10n.text("Record purchase installment"), subtitle: property.name,
      validation: validation, error: error, actionTitle: L10n.text("Save"),
      cancel: { if !saving { dismiss() } }, submit: {
        guard let result else { return }
        Task { await submit(result) }
      }, submitAndNew: nil, showsValidationSuccess: false, usesSolidPrimaryAction: true, contentHeight: 510, width: 780
    ) {
      VStack(alignment: .leading, spacing: 12) {
        milestoneSummary(outstanding)
        WorkbenchColumns(minimumPrimaryWidth: 325, secondaryWidth: 300) {
          VStack(alignment: .leading, spacing: 12) {
            paymentFields
            fundingFields(payment, loans: loans, loan: loan, draws: availableDraws, draw: draw)
          }
          previewCard(outstanding: outstanding, paid: try? parsed.get(), result: result, loan: loan, draw: draw)
        }
      }
      .disabled(saving)
    }
    .labeledContentStyle(EstateReportValueStyle())
    .interactiveDismissDisabled(saving)
    .onChange(of: date) { _, _ in error = nil }
    .onChange(of: amount) { _, _ in error = nil }
    .onChange(of: route) { _, _ in error = nil }
    .onChange(of: loanID) { _, _ in error = nil }
    .onChange(of: drawID) { _, _ in error = nil }
    .onChange(of: drawAmount) { _, _ in error = nil }
  }

  private func milestoneSummary(_ outstanding: Decimal?) -> some View {
    HStack(alignment: .top, spacing: 18) {
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.text("Milestone")).font(.caption).foregroundStyle(.secondary)
        Text(milestone.name).font(.subheadline.weight(.semibold))
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      VStack(alignment: .trailing, spacing: 4) {
        Text(L10n.text("Open purchase installment")).font(.caption).foregroundStyle(.secondary)
        FinancialValue(estateMoney(outstanding, property.currency)).monospacedDigit().fontWeight(.semibold)
      }
    }
    .padding(12)
    .background(WorkbenchStyle.background, in: RoundedRectangle(cornerRadius: 10))
  }

  private var paymentFields: some View {
    BookingCard(L10n.text("Purchase price payment")) {
      BookingField(L10n.text("Payment date")) {
        DatePicker(L10n.text("Payment date"), selection: $date, in: ...latestDate, displayedComponents: .date)
      }
      BookingField(L10n.text("Amount paid")) {
        TextField(L10n.text("Amount paid"), text: $amount).monospacedDigit()
      }
    }
  }

  private func fundingFields(_ payment: Payment, loans: [RealEstateEntry], loan: RealEstateEntry?,
    draws: [Payment.AvailableDraw], draw: Payment.AvailableDraw?
  ) -> some View {
    BookingCard(L10n.text("Installment financing")) {
      BookingField(L10n.text("Payment method")) {
        Picker(L10n.text("Payment method"), selection: $route) {
          Text(L10n.text("Bank paid the developer directly")).tag(Route.direct)
          Text(L10n.text("Own funds")).tag(Route.equity)
          Text(L10n.text("Link a recorded drawdown")).tag(Route.existing)
        }
      }
      switch route {
      case .equity:
        EmptyView()
      case .direct:
        directFields(payment, loans: loans, loan: loan)
        if let loan, draws.contains(where: { $0.loan.id == loan.id }) {
          Text(L10n.text("You can also link an existing drawdown for this loan."))
            .font(.caption).foregroundStyle(.secondary)
        }
      case .existing:
        existingFields(draws, draw: draw)
      }
    }
  }

  @ViewBuilder private func directFields(_ payment: Payment, loans: [RealEstateEntry], loan: RealEstateEntry?) -> some View {
    if loans.count == 1, let loan {
      LabeledContent(L10n.text("Loan"), value: loan.name)
    } else if !loans.isEmpty {
      BookingField(L10n.text("Loan")) {
        Picker(L10n.text("Loan"), selection: $loanID) {
          Text(L10n.text("Select a loan.")).tag(UUID?.none)
          if let loanID, loan == nil { Text(L10n.text("Loan unavailable for this date")).tag(Optional(loanID)) }
          ForEach(loans) { Text($0.name).tag(Optional($0.id)) }
        }
      }
    }
    if let loan {
      valueLine("Remaining credit", payment.remainingCredit(for: loan)).font(.caption)
      BookingField(L10n.text("Drawdown amount")) {
        TextField(L10n.text("Drawdown amount"), text: Binding(get: { drawAmount ?? amount }, set: { drawAmount = $0 }))
          .monospacedDigit()
      }
    }
  }

  @ViewBuilder private func existingFields(_ draws: [Payment.AvailableDraw], draw: Payment.AvailableDraw?) -> some View {
    if draws.count == 1, let draw {
      LabeledContent(L10n.text("Recorded drawdown"), value: drawLabel(draw))
    } else if !draws.isEmpty {
      BookingField(L10n.text("Recorded drawdown")) {
        Picker(L10n.text("Recorded drawdown"), selection: $drawID) {
          Text(L10n.text("Select a recorded drawdown.")).tag(UUID?.none)
          if let drawID, draw == nil { Text(L10n.text("Drawdown unavailable for this date")).tag(Optional(drawID)) }
          ForEach(draws) { Text(drawLabel($0)).tag(Optional($0.id)) }
        }
      }
    }
    if let draw { valueLine("Available to allocate", draw.available).font(.caption) }
  }

  private func drawLabel(_ draw: Payment.AvailableDraw) -> String {
    [draw.loan.name, WorkbenchFormat.dayLabel(draw.draw.day), estateMoney(draw.available, property.currency)]
      .joined(separator: " · ")
  }

  private func previewCard(outstanding: Decimal?, paid: Decimal?, result: Payment.Result?,
    loan: RealEstateEntry?, draw: Payment.AvailableDraw?
  ) -> some View {
    BookingCard(L10n.text("On save")) {
      valueLine("Purchase price payment", paid)
      if route != .equity {
        valueLine(route == .direct ? "New drawdown" : "Allocated drawdown", result?.funded)
      }
      if let result, result.paid > result.funded {
        valueLine("From own funds", result.paid - result.funded)
      }
      if let previewLoan = result?.loan ?? (route == .existing ? draw?.loan : route == .direct ? loan : nil) {
        Divider()
        Text(previewLoan.name).font(.subheadline.weight(.semibold))
        valueLine("Outstanding debt after payment", result?.balance)
        if route == .existing {
          Text(L10n.text("The recorded drawdown is already included in the loan balance."))
            .font(.caption).foregroundStyle(.secondary)
        }
        valueLine("Remaining credit", result?.available)
      }
      Divider()
      valueLine("Open installment after payment", result?.outstanding ?? outstanding).fontWeight(.semibold)
    }
  }

  private func valueLine(_ title: String, _ amount: Decimal?) -> some View {
    LabeledContent(L10n.text(title)) {
      FinancialValue(estateMoney(amount, property.currency)).monospacedDigit()
    }
    .font(.subheadline)
  }

  private func paidAmount() throws -> Decimal {
    let amount = try WorkbenchFormat.localizedDecimal(self.amount, label: L10n.text("Amount paid"))
    guard let paid = WorkbenchFormat.decimal(amount) else { throw Payment.InputError.paymentAmount }
    return paid
  }

  private func preview(_ payment: Payment, paid: Decimal,
    loan: RealEstateEntry?, draw: Payment.AvailableDraw?
  ) throws -> Payment.Result {
    let funding: Payment.Funding
    switch route {
    case .equity:
      funding = .equity
    case .direct:
      guard let loan else { throw Payment.InputError.loan }
      let amount = try WorkbenchFormat.localizedDecimal(drawAmount ?? self.amount, label: L10n.text("Drawdown amount"))
      guard let value = WorkbenchFormat.decimal(amount) else { throw Payment.InputError.disbursementAmount }
      funding = .direct(loanID: loan.id, amount: value)
    case .existing:
      guard let draw else { throw Payment.InputError.existingDraw }
      funding = .existing(drawID: draw.id)
    }
    return try payment.prepare(paid: paid, funding: funding, latestDay: WorkbenchFormat.iso(latestDate),
      paymentName: RealEstateKind.purchasePayment.title, drawName: RealEstateKind.draw.title)
  }

  private func validationMessage(_ calculation: Result<Payment.Result, Error>) -> String? {
    guard case .failure(let failure) = calculation else { return nil }
    guard let input = failure as? Payment.InputError else { return failure.localizedDescription }
    return switch input {
    case .paymentDate: L10n.text("Choose a payment date up to today.")
    case .openAmount: L10n.text("There is no payable amount for this milestone.")
    case .paymentAmount: L10n.text("Enter a payment greater than zero and within the open installment.")
    case .loan: L10n.text("Select a loan available on the payment date.")
    case .disbursementAmount: L10n.text("Enter a drawdown greater than zero and within the payment amount.")
    case .creditUnavailable: L10n.text("The remaining credit for this loan could not be determined.")
    case .creditExceeded: L10n.text("The drawdown exceeds the remaining credit.")
    case .installmentFundingExceeded: L10n.text("This milestone already has drawdowns. Link them or enter only the still unfunded amount.")
    case .existingDraw: L10n.text("Select a recorded drawdown available for this milestone.")
    case .invalidFundingLink: L10n.text("Review the linked purchase payment before changing this disbursement.")
    }
  }

  private func submit(_ result: Payment.Result) async {
    guard !saving, !hidden else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      if try await save(result.property) { dismiss() }
      else { error = L10n.text("The property could not be saved.") }
    } catch {
      self.error = error.localizedDescription
    }
  }
}

package struct EstateInstallmentPaymentPreview: View {
  private let property: RealEstateProperty
  private let document: PortfolioDocument

  package init(property: RealEstateProperty, document: PortfolioDocument) {
    self.property = property
    self.document = document
  }

  package var body: some View {
    if let date = WorkbenchFormat.day("2027-04-01"),
      let milestone = property.entries.first(where: { $0.kind == .milestone && $0.day == "2027-04-01" }) {
      EstateInstallmentPaymentSheet(property: property, milestone: milestone, document: document,
        date: date, latestDate: date, selectedLoanID: property.entries.first(where: { $0.kind == .loan })?.id,
        save: { _ in false })
    }
  }
}
