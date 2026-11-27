import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct PlansPage: View {
  @ObservedObject package var model: FeatureModel
  @State private var editor: EditableItem<InvestmentPlan>?
  @State private var selection: String?
  private let initialPreviewThrough: Date?
  private let showsMonthSheet: Bool

  package init(
    model: FeatureModel, initialSelection: String? = nil, initialPreviewThrough: Date? = nil,
    showsMonthSheet: Bool = false
  ) {
    self.model = model
    self.initialPreviewThrough = initialPreviewThrough
    self.showsMonthSheet = showsMonthSheet
    _selection = State(initialValue: initialSelection)
  }

  package var body: some View {
    let plans = model.document.plans
    let selected = plans.first { $0.id == selection }
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      PageTitle(
        title: L10n.text("Investment Plans"),
        subtitle: L10n.text("Manage recurring purchases and account transactions.")
      ) {
        if !plans.isEmpty { addPlan }
      }
      if plans.isEmpty {
        Panel {
          EmptyPanel(
            title: L10n.text("No investment plans"),
            message: L10n.text("Create an investment plan to record recurring transactions."),
            symbol: "calendar.badge.clock"
          ) { addPlan }
        }
      } else {
        WorkbenchColumns(
          minimumPrimaryWidth: 540, secondaryWidth: selected == nil ? 0 : 338,
          spacing: selected == nil ? 0 : WorkbenchStyle.pageSpacing
        ) {
          overview(plans)
          if let selected {
            PlanSelectionInspector(
              plan: selected, model: model, initialPreviewThrough: initialPreviewThrough,
              showsMonthSheet: showsMonthSheet,
              edit: { edit(selected) }
            )
            .frame(height: max(485, tableHeight(plans.count, rowHeight: 44)))
            .id(selected.id)
          } else {
            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
          }
        }
      }
    }
    .frame(maxHeight: .infinity, alignment: .topLeading)
    .onChange(of: plans.map(\.id)) { _, ids in
      if let selection, !ids.contains(selection) { self.selection = nil }
    }
    .sheet(item: $editor) { item in PlanSheet(row: item.row, model: model) }
  }

  private var addPlan: some View {
    Button {
      editor = EditableItem(row: nil)
    } label: {
      Label(L10n.text("Add investment plan"), systemImage: "plus")
    }
    .cockpitProminentButtonStyle()
  }

  private func edit(_ plan: InvestmentPlan) {
    editor = EditableItem(row: plan)
  }

  private func overview(_ plans: [InvestmentPlan]) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        PanelTitle(
          L10n.text("Investment Plan Overview"),
          plans.count == 1 ? L10n.text("1 investment plan")
            : L10n.text("%@ investment plans", plans.count.formatted())
        )
        .padding(WorkbenchStyle.panelInset)
        Divider()
        table(plans)
      }
      .clipShape(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
    }
  }

  private func table(_ plans: [InvestmentPlan]) -> some View {
    SortableTable(plans, selection: $selection) { sort in
      TableColumn(L10n.text("Investment plan"), sortUsing: sort.text("plan", { $0.name })) { plan in
        HStack(spacing: 7) {
          TableSelectionMark(selected: selection == plan.id)
          Image(systemName: "calendar")
            .foregroundStyle(WorkbenchStyle.teal)
            .frame(width: 28, height: 28)
            .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(plan.name).fontWeight(.medium).lineLimit(1)
            Text(plan.displayType).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
        }
        .help(plan.name)
        .padding(.vertical, 3)
      }.width(min: 150, ideal: 250)
      TableColumn(L10n.text("Start date"), sortUsing: sort.text("start", { $0.start })) { plan in
        Text(WorkbenchFormat.dayLabel(plan.start)).monospacedDigit().lineLimit(1)
      }.width(min: 82, ideal: 104)
      TableColumn(
        L10n.text("Interval"),
        sortUsing: sort.number(
          "interval",
          { $0.interval > 100 ? Double($0.interval - 100) * 7 : Double($0.interval) * 365.25 / 12 })
      ) { plan in
        Text(plan.shortInterval).lineLimit(1)
      }.width(min: 70, ideal: 94)
      TableColumn(L10n.text("Amount"), sortUsing: sort.decimal("amount", { $0.amount })) { plan in
        FinancialValue(plan.displayAmount(in: model.document))
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
      }.width(min: 86, ideal: 116).alignment(.trailing)
      TableColumn(
        L10n.text("Executions"),
        sortUsing: sort.number("executions", { Double($0.transactionIds.count) })
      ) { plan in
        Text(plan.transactionIds.count, format: .number).monospacedDigit()
      }.width(min: 87, ideal: 105).alignment(.trailing)
    }
    .contextMenu(forSelectionType: String.self) { ids in
      if let plan = plans.first(where: { ids.contains($0.id) }) {
        Button(L10n.text("Edit investment plan")) { edit(plan) }
      }
    } primaryAction: { ids in
      if let plan = plans.first(where: { ids.contains($0.id) }) { edit(plan) }
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: max(125, tableHeight(plans.count, rowHeight: 44, maxHeight: .infinity)))
    .accessibilityIdentifier("investment-plans-table")
  }
}

extension InvestmentPlan {
  var displayType: String {
    planTypes.first { $0.0 == (type ?? "PURCHASE_OR_DELIVERY") }?.1 ?? type ?? "—"
  }

  fileprivate var shortInterval: String {
    interval > 100
      ? L10n.text("Every %@ wk.", (interval - 100).formatted())
      : L10n.text("Every %@ mo.", interval.formatted())
  }

  var intervalSummary: String {
    switch interval {
    case 1: L10n.text("Monthly")
    case 101: L10n.text("Weekly")
    default: shortInterval
    }
  }

  func displayAmount(in document: PortfolioDocument) -> String {
    let account = accountId
      ?? document.portfolios.first { $0.id == portfolioId }?.referenceAccountId
    let currency = document.accounts.first { $0.id == account }?.currency ?? document.baseCurrency
    return WorkbenchFormat.money(amount, currency)
  }
}
