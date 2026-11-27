import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateLoanContracts: View {
  let phase: EstateReportPhase<EstateFinancingValues>
  let currency: String
  let showProperty: Bool
  let open: (EstateRecord) -> Void
  let add: (RealEstateKind, RealEstateProperty, UUID?) -> Void
  let confirmLoan: (EstateRecord) -> Void
  let confirmBalance: (EstateRecord) -> Void

  var body: some View {
    let contracts = phase.value?.contracts ?? []
    let firstFunded = contracts.first { ($0.drawn ?? 0) > 0 }?.id
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(title: L10n.text("Loan agreements"), subtitle: nil) {
          if !contracts.isEmpty {
            Text(contracts.count == 1 ? L10n.text("1 contract") : L10n.text("%lld contracts", contracts.count))
              .font(.subheadline).foregroundStyle(.secondary)
          }
        }
        if phase.isLoading {
          EstatePendingValues(["Commitment", "Disbursed", "Available to draw", "Outstanding debt"])
        } else if let error = phase.error {
          EstateReportError(message: error)
        } else if contracts.isEmpty {
          Text(L10n.text("No loan agreements")).foregroundStyle(.secondary)
        } else {
          ForEach(contracts) { contract in
            Divider()
            EstateLoanContractRow(contract: contract, currency: currency, showProperty: showProperty,
              initiallyExpanded: contract.id == firstFunded, open: open, add: add,
              confirmLoan: confirmLoan, confirmBalance: confirmBalance)
          }
        }
      }
      .padding(WorkbenchStyle.panelInset)
    }
  }
}

private struct EstateLoanContractRow: View {
  let contract: EstateLoanContract
  let currency: String
  let showProperty: Bool
  let initiallyExpanded: Bool
  let open: (EstateRecord) -> Void
  let add: (RealEstateKind, RealEstateProperty, UUID?) -> Void
  let confirmLoan: (EstateRecord) -> Void
  let confirmBalance: (EstateRecord) -> Void

  @Environment(\.hidesFinancialValues) private var hidden
  @State private var expanded: Bool?

  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack(spacing: 9) {
        Image(systemName: "building.columns")
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 34, height: 34)
          .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(contract.loan.name).font(.headline).accessibilityAddTraits(.isHeader)
          if showProperty {
            Text(contract.owner.name).font(.caption).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 8)
        if !hidden { statusBadge }
      }
      fields([
        ("Commitment", estateMoney(contract.commitment, contract.owner.currency)),
        ("Disbursed", estateMoney(contract.drawn, contract.owner.currency)),
        ("Available to draw", estateMoney(contract.remaining, contract.owner.currency)),
        ("Outstanding debt", estateMoney(contract.balance, contract.owner.currency)),
      ], emphasized: 3)
      if !hidden, contract.balance != nil {
        let source = contract.statementDay.map { L10n.text("Reconciled as of %@", WorkbenchFormat.dayLabel($0)) }
          ?? L10n.text("Calculated from disbursements and principal repayments")
        Text(source).font(.caption).foregroundStyle(.secondary)
      }
      if !hidden, let share = contract.drawnShare {
        let label = L10n.text("%@ drawn", WorkbenchFormat.percent(share * 100, fractionDigits: 0...1))
        HStack(spacing: 10) {
          ProgressView(value: share)
            .progressViewStyle(.linear).tint(WorkbenchStyle.teal)
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(verbatim: ""))
          Text(label).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            .fixedSize().accessibilityHidden(true)
        }
      }
      Divider()
      DisclosureGroup(isExpanded: Binding(get: { expanded ?? (initiallyExpanded && !hidden) }, set: { expanded = $0 })) {
        VStack(alignment: .leading, spacing: 12) {
          fields([
            ("Interest paid to date", estateMoney(contract.paid?.interest, currency)),
            ("Principal paid", estateMoney(contract.paid?.principal, currency)),
            ("Borrowing rate", WorkbenchFormat.percent(contract.loan.number("rate").map {
              NSDecimalNumber(decimal: $0).doubleValue
            })),
            ("Fixed rate until", contract.fixedRateEnd.map { WorkbenchFormat.dayLabel($0) } ?? "—"),
          ])
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { actions }
            VStack(alignment: .leading, spacing: 8) { actions }
          }
        }
        .padding(.top, 10)
      } label: {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) {
            Text(L10n.text("Contract details")).fontWeight(.medium).fixedSize()
            Spacer(minLength: 10)
            monthlyRate.fixedSize()
          }
          VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text("Contract details")).fontWeight(.medium)
            monthlyRate
          }
        }
      }
      .tint(WorkbenchStyle.teal)
    }
    .padding(.vertical, 3)
  }

  private var statusBadge: some View {
    let share = contract.drawnShare
    let funded = (share ?? 0) > 0
    let title: String
    if contract.loan.planned { title = "Planned" }
    else if let share {
      if share == 0 { title = "Undrawn" }
      else { title = share < 1 ? "Partially drawn" : "Fully drawn" }
    } else { title = "Draw share unavailable" }
    return Text(L10n.text(title)).font(.caption.weight(.semibold))
      .foregroundStyle(funded ? WorkbenchStyle.teal : Color.secondary)
      .padding(.horizontal, 9).padding(.vertical, 4)
      .background((funded ? WorkbenchStyle.teal : Color.secondary).opacity(0.10), in: Capsule())
  }

  private var monthlyRate: some View {
    HStack(spacing: 6) {
      Text(L10n.text("Monthly payment")).foregroundStyle(.secondary)
      FinancialValue(estateMoney(contract.loan.number("monthly"), contract.owner.currency))
        .fontWeight(.semibold).monospacedDigit()
    }
    .font(.subheadline)
  }

  private func fields(_ values: [(title: String, value: String)], emphasized: Int? = nil) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: 14) {
        ForEach(values.indices, id: \.self) { index in
          field(values[index], emphasized: index == emphasized)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 112, maxWidth: .infinity, alignment: .leading)
        }
      }
      LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
        alignment: .leading, spacing: 10) {
        ForEach(values.indices, id: \.self) { index in
          field(values[index], emphasized: index == emphasized)
        }
      }
    }
  }

  private func field(_ value: (title: String, value: String), emphasized: Bool) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(L10n.text(value.title)).font(.caption).foregroundStyle(.secondary)
      FinancialValue(value.value)
        .font(.body.weight(emphasized ? .bold : .semibold)).monospacedDigit()
        .foregroundStyle(emphasized ? WorkbenchStyle.teal : Color.primary)
    }
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var actions: some View {
    let row = EstateRecord(owner: contract.owner, entry: contract.loan)
    Button(L10n.text("Edit %@", RealEstateKind.loan.title)) { open(row) }
      .estateActionStyle().disabled(hidden).fixedSize()
    Button(L10n.text("Record disbursement")) { add(.draw, contract.owner, contract.id) }
      .estateActionStyle().disabled(hidden).fixedSize()
    if contract.loan.planned {
      Button(L10n.text("Confirm loan")) { confirmLoan(row) }
        .estateActionStyle().disabled(hidden).fixedSize()
    } else {
      Button(L10n.text("Loan payment")) { add(.payment, contract.owner, contract.id) }
        .estateActionStyle().disabled(hidden).fixedSize()
      Button(RealEstateKind.refinance.addTitle) { add(.refinance, contract.owner, contract.id) }
        .estateActionStyle().disabled(hidden).fixedSize()
    }
    Button(RealEstateKind.balance.addTitle) { confirmBalance(row) }
      .estateActionStyle().disabled(hidden).fixedSize()
  }
}
