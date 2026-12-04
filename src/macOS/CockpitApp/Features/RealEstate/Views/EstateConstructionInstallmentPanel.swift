import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateConstructionInstallmentPanel: View {
  let report: EstateConstructionInstallments?
  let currency: String
  let loading: Bool
  let recordPayment: (RealEstateEntry) -> Void

  @State private var expansion = Expansion.automatic
  @State private var compact = false
  @Environment(\.hidesFinancialValues) private var hidden

  private enum Expansion { case automatic, collapsed, milestone(UUID) }

  private enum Column {
    static let date: CGFloat = 87
    static let amount: CGFloat = 113
    static let status: CGFloat = 120
    static let chevron: CGFloat = 12
    static let spacing: CGFloat = 10
  }

  var body: some View {
    let rows = report?.rows ?? []
    let expandedID = expandedMilestone(in: rows)
    return Panel {
      VStack(alignment: .leading, spacing: 0) {
        PanelTitle(title: L10n.text("Construction installments"), subtitle: nil) {
          if !rows.isEmpty { summary }
        }
        .padding(WorkbenchStyle.panelInset)

        if loading {
          Divider()
          EstatePendingValues(["Installment", "Open amount"]).padding(WorkbenchStyle.panelInset)
        } else if rows.isEmpty {
          Divider()
          Text(L10n.text("No matching construction milestones"))
            .foregroundStyle(.secondary).padding(WorkbenchStyle.panelInset)
        } else {
          if !compact {
            Divider()
            columnHeader
          }
          ForEach(rows) { row in
            Divider()
            milestone(row, expanded: expandedID == row.id)
          }
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
    .onGeometryChange(for: Bool.self) { $0.size.width < 650 } action: { compact = $0 }
  }

  @ViewBuilder private var summary: some View {
    if let paid = report?.paid, let expected = report?.expected {
      FinancialValue(L10n.text("%@ of %@ paid", estateMoney(paid, currency), estateMoney(expected, currency)))
        .font(.subheadline.weight(.medium)).monospacedDigit()
    } else {
      Text(L10n.text(hidden ? "Values hidden" : "Purchase payment total unavailable"))
        .font(.subheadline).foregroundStyle(.secondary)
    }
  }

  private var columnHeader: some View {
    HStack(spacing: Column.spacing) {
      Text(L10n.text("Scheduled date")).frame(width: Column.date, alignment: .leading)
      Text(L10n.text("Milestone")).frame(maxWidth: .infinity, alignment: .leading)
      Text(L10n.text("Installment")).frame(width: Column.amount, alignment: .trailing)
      Text(L10n.text("Open amount")).frame(width: Column.amount, alignment: .trailing)
      Text(L10n.text("Payment status")).frame(width: Column.status, alignment: .leading)
      Color.clear.frame(width: Column.chevron, height: 1)
    }
    .font(.caption.weight(.semibold))
    .foregroundStyle(.secondary)
    .padding(.horizontal, WorkbenchStyle.panelInset)
    .padding(.vertical, 8)
    .background(WorkbenchStyle.background.opacity(0.65), in: Rectangle())
    .accessibilityHidden(true)
  }

  private func expandedMilestone(in rows: [EstateInstallmentProgress]) -> UUID? {
    switch expansion {
    case .automatic: rows.first?.id
    case .collapsed: nil
    case .milestone(let id): rows.contains { $0.id == id } ? id : nil
    }
  }

  @ViewBuilder private func milestone(_ row: EstateInstallmentProgress, expanded: Bool) -> some View {
    let date = WorkbenchFormat.dayLabel(row.milestone.day)
    Button {
      expansion = expanded ? .collapsed : .milestone(row.id)
    } label: {
      Group {
        if compact { compactSummary(row, date: date, expanded: expanded) }
        else { wideSummary(row, date: date, expanded: expanded) }
      }
      .frame(maxWidth: .infinity, minHeight: 43, alignment: .leading)
      .padding(.horizontal, WorkbenchStyle.panelInset)
      .padding(.vertical, 5)
      .background(expanded ? WorkbenchStyle.teal.opacity(0.11) : Color.clear, in: Rectangle())
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(row.milestone.name))
    .accessibilityValue(Text(accessibleSummary(row, date: date)))
    .accessibilityHint(Text(L10n.text(expanded ? "Hide milestone details" : "Show milestone details")))

    if expanded {
      paymentDetails(row)
        .padding(WorkbenchStyle.panelInset)
    }
  }

  private func wideSummary(_ row: EstateInstallmentProgress, date: String, expanded: Bool) -> some View {
    HStack(spacing: Column.spacing) {
      Text(date).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        .frame(width: Column.date, alignment: .leading)
      Text(row.milestone.name).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      amount(row.amounts.expected).frame(width: Column.amount, alignment: .trailing)
      amount(row.amounts.outstandingPayment).fontWeight(.semibold).frame(width: Column.amount, alignment: .trailing)
      status(row).frame(width: Column.status, alignment: .leading)
      chevron(expanded)
    }
  }

  private func compactSummary(_ row: EstateInstallmentProgress, date: String, expanded: Bool) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Text(date).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        Spacer(minLength: 0)
        status(row)
        chevron(expanded)
      }
      Text(row.milestone.name).fontWeight(.semibold)
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          Text(L10n.text("Installment")).font(.caption).foregroundStyle(.secondary)
          amount(row.amounts.expected)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(L10n.text("Open amount")).font(.caption).foregroundStyle(.secondary)
          amount(row.amounts.outstandingPayment).fontWeight(.semibold)
        }
      }
    }
    .padding(.vertical, 3)
  }

  private func amount(_ value: Decimal?) -> some View {
    FinancialValue(estateMoney(value, currency)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
  }

  private func chevron(_ expanded: Bool) -> some View {
    Image(systemName: expanded ? "chevron.down" : "chevron.right")
      .font(.caption.weight(.semibold)).foregroundStyle(expanded ? WorkbenchStyle.teal : Color.secondary)
      .frame(width: Column.chevron).accessibilityHidden(true)
  }

  @ViewBuilder private func status(_ row: EstateInstallmentProgress) -> some View {
    if hidden {
      FinancialValue("").font(.caption)
    } else {
      let badge = row.paymentStatus
      Text(badge.title).font(.caption.weight(.semibold))
        .foregroundStyle(badge.tint)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(badge.tint.opacity(0.12), in: Capsule())
    }
  }

  private func accessibleSummary(_ row: EstateInstallmentProgress, date: String) -> String {
    guard !hidden else { return date + ", " + L10n.text("Values hidden") }
    return [date,
      L10n.text("Installment") + " " + estateMoney(row.amounts.expected, currency),
      L10n.text("Open amount") + " " + estateMoney(row.amounts.outstandingPayment, currency),
      row.paymentStatus.title].joined(separator: ", ")
  }

  private func paymentDetails(_ row: EstateInstallmentProgress) -> some View {
    let layout = compact
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 26))
    return layout {
      VStack(alignment: .leading, spacing: 9) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: 20) { paymentFigures(row) }
            .fixedSize(horizontal: true, vertical: false)
          VStack(alignment: .leading, spacing: 8) { paymentFigures(row) }
        }
        if !hidden, let percent = row.drawPercent, percent.isFinite {
          HStack(spacing: 8) {
            ProgressView(value: min(percent, 100), total: 100)
              .progressViewStyle(.linear)
              .tint(WorkbenchStyle.teal)
              .accessibilityHidden(true)
            Text(L10n.text("%@ drawn", WorkbenchFormat.percent(percent, fractionDigits: 0...1)))
              .font(.caption).foregroundStyle(.secondary).monospacedDigit()
              .fixedSize()
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if hidden || (row.amounts.outstandingPayment ?? 0) > 0 {
        Button(L10n.text("Record payment"), systemImage: "plus") { recordPayment(row.milestone) }
          .cockpitProminentButtonStyle().controlSize(.small).disabled(hidden)
      }
    }
  }

  @ViewBuilder private func paymentFigures(_ row: EstateInstallmentProgress) -> some View {
    detailValue("Paid", row.amounts.paid)
    detailValue("Confirmed drawdowns", row.amounts.disbursed)
    detailValue("Without linked drawdown", row.amounts.fundingGap)
  }

  private func detailValue(_ title: String, _ value: Decimal?) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(L10n.text(title)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      amount(value).fontWeight(.medium)
    }
    .font(.subheadline)
    .accessibilityElement(children: .combine)
  }
}

extension EstateInstallmentProgress.PaymentStatus {
  var title: String {
    switch self {
    case .scheduled: L10n.text("Installment scheduled")
    case .open: L10n.text("Installment due")
    case .partial: L10n.text("Installment partially paid")
    case .paid: L10n.text("Paid")
    case .noPayment: L10n.text("No payment due")
    case .unavailable: L10n.text("Payment status unavailable")
    }
  }

  fileprivate var tint: Color {
    switch self {
    case .open, .partial: WorkbenchStyle.gold
    case .paid: WorkbenchStyle.teal
    case .scheduled, .noPayment, .unavailable: .secondary
    }
  }
}
