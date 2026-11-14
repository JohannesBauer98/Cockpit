import AppContracts
import AppInterface
import DesktopComponents
import Foundation
import PortfolioCore
import SwiftUI

package struct TaxonomySummary: View {
  package let allocation: TaxonomyAllocation?

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 20) {
        Text(L10n.text("Total Assets")).foregroundStyle(.secondary)
        amount
        categoryCount.font(.subheadline).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text(L10n.text("Total Assets")).font(.subheadline).foregroundStyle(.secondary)
        amount
        categoryCount.font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 8)
  }

  @ViewBuilder private var categoryCount: some View {
    if let allocation {
      Text(L10n.text("%@ categories", String(TaxonomyDistribution(allocation).categoryCount)))
    } else {
      LoadingBar(width: 76)
    }
  }

  private var amount: some View {
    LoadingValueLabel(isLoading: allocation == nil, width: 100, height: 15) {
      FinancialValue(WorkbenchFormat.money(allocation?.totalValue, allocation?.currency ?? ""))
        .font(.system(size: 27, weight: .semibold)).monospacedDigit()
    }
  }

  package init(allocation: TaxonomyAllocation?) {
    self.allocation = allocation
  }
}

package struct TaxonomyDistributionPanel: View {
  package let allocation: TaxonomyAllocation?
  package let taxonomy: Taxonomy
  package var isTarget = false

  package var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 16) {
        PanelTitle(
          isTarget ? L10n.text("Desired Distribution") : L10n.text("Current Distribution"),
          isTarget
            ? L10n.text("Your target weights for the top-level categories.")
            : L10n.text("How your assets are allocated today."))
        TaxonomyDistributionChart(allocation: allocation, taxonomy: taxonomy, isTarget: isTarget)
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  package init(allocation: TaxonomyAllocation?, taxonomy: Taxonomy, isTarget: Bool = false) {
    self.allocation = allocation
    self.taxonomy = taxonomy
    self.isTarget = isTarget
  }
}

package struct TaxonomyComparison: View {
  package let allocation: TaxonomyAllocation
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  package var body: some View {
    // SortableTable pins rows to the bottom; keep category rows below the total.
    SortableTable(allocation.items, pinned: { $0.depth != 0 }) { sort in
      TableColumn(L10n.text("Category"), sortUsing: sort.text("category", { $0.name })) { row in
        category(row).fontWeight(row.depth == 0 ? .semibold : .regular)
          .frame(minHeight: 44)
      }.width(min: 145, ideal: 180)
      TableColumn(L10n.text("Actual Value"), sortUsing: sort.decimal("actual", { $0.actualValue }))
      { row in
        value(row.actualValue, percent: row.actualPercent, isTotal: row.depth == 0)
      }.width(min: 110, ideal: 135)
      TableColumn(L10n.text("Target Value"), sortUsing: sort.decimal("target", { $0.targetValue }))
      { row in
        value(row.targetValue, percent: row.targetPercent, isTotal: row.depth == 0)
      }.width(min: 110, ideal: 135)
      TableColumn(
        L10n.text("Weighting · Actual / Target"),
        sortUsing: sort.number("weight", financial: true, { $0.actualPercent })
      ) { row in
        weights(row)
      }.width(min: 130, ideal: 170)
      TableColumn(
        L10n.text("Deviation"),
        sortUsing: sort.number(
          "deviation", financial: true, { TaxonomyDistribution.percentagePointDifference($0) })
      ) { row in
        VStack(alignment: .trailing, spacing: 3) {
          FinancialValue(pointLabel(row))
            .foregroundStyle(deviationColor(row))
            .help(L10n.text("Deviation in percentage points"))
          FinancialValue(WorkbenchFormat.money(row.difference, allocation.currency))
            .font(.caption).foregroundStyle(.secondary)
        }
        .monospacedDigit().lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .trailing)
      }.width(min: 110, ideal: 125)
      TableColumn(
        L10n.text("Adjustment to Target"),
        sortUsing: sort.decimal(
          "adjustment",
          {
            WorkbenchFormat.decimal($0.difference).map { NSDecimalNumber(decimal: -$0).stringValue }
          })
      ) { row in
        adjustment(row).monospacedDigit().lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }.width(min: 130, ideal: 155)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(allocation.items.count, rowHeight: 54, maxHeight: 570))
    HStack(spacing: 16) {
      Label(L10n.text("Actual Weight"), systemImage: "minus")
        .foregroundStyle(AllocationStyle.accent)
      HStack(spacing: 6) {
        Rectangle().fill(.secondary).frame(width: 1, height: 12).accessibilityHidden(true)
        Text(L10n.text("Target Weight"))
      }
      Text(L10n.text("Deviation in percentage points"))
    }.font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
  }

  private func category(_ row: CategoryAllocation) -> some View {
    HStack(spacing: 8) {
      if !hidesFinancialValues,
        let index = TaxonomyDistribution.colorIndex(row, in: allocation.items)
      {
        Circle().fill(AllocationStyle.holdingColors[index % AllocationStyle.holdingColors.count])
          .frame(width: 8, height: 8).accessibilityHidden(true)
      }
      Text(row.name).lineLimit(2)
    }.padding(.leading, CGFloat(min(max(row.depth - 1, 0), 7) * 12))
  }

  private func value(_ amount: String?, percent: Double?, isTotal: Bool) -> some View {
    VStack(alignment: .trailing, spacing: 3) {
      FinancialValue(WorkbenchFormat.money(amount, allocation.currency))
        .fontWeight(isTotal ? .semibold : .regular)
      FinancialValue(WorkbenchFormat.percent(percent))
        .font(.caption).foregroundStyle(.secondary)
    }
    .monospacedDigit().lineLimit(1)
    .frame(maxWidth: .infinity, alignment: .trailing)
  }

  private func weights(_ row: CategoryAllocation) -> some View {
    Group {
      if hidesFinancialValues {
        FinancialValue("")
      } else {
        TaxonomyWeightBar(actual: row.actualPercent, target: row.targetPercent)
          .frame(height: 12)
          .accessibilityLabel(L10n.text("Weighting · Actual / Target"))
          .accessibilityValue(
            WorkbenchFormat.percent(row.actualPercent) + " / "
              + WorkbenchFormat.percent(row.targetPercent))
      }
    }
  }

  private func pointLabel(_ row: CategoryAllocation) -> String {
    guard let difference = TaxonomyDistribution.percentagePointDifference(row) else { return "—" }
    let value =
      (difference > 0 ? "+" : "")
      + difference.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
    return L10n.text("%@ pp", value)
  }

  private func deviationColor(_ row: CategoryAllocation) -> Color {
    guard !hidesFinancialValues,
      let difference = TaxonomyDistribution.percentagePointDifference(row), difference != 0
    else { return .secondary }
    return difference < 0 ? WorkbenchStyle.gold : WorkbenchStyle.teal
  }

  @ViewBuilder private func adjustment(_ row: CategoryAllocation) -> some View {
    if hidesFinancialValues {
      FinancialValue("")
    } else if let difference = WorkbenchFormat.decimal(row.difference), difference != 0 {
      let amount = WorkbenchFormat.money(
        NSDecimalNumber(decimal: abs(difference)).stringValue,
        allocation.currency)
      VStack(alignment: .trailing, spacing: 3) {
        Text(difference < 0 ? L10n.text("Add to target") : L10n.text("Reduce to target"))
        FinancialValue(amount)
      }
      .foregroundStyle(difference < 0 ? WorkbenchStyle.teal : Color.primary)
    } else {
      Text(row.difference == nil ? "—" : L10n.text("No Adjustment")).foregroundStyle(.secondary)
    }
  }

  package init(allocation: TaxonomyAllocation) {
    self.allocation = allocation
  }
}

package struct TaxonomyWeightBar: View {
  package let actual: Double?
  package let target: Double?

  package var body: some View {
    GeometryReader { geometry in
      let scale = max(100, max(actual ?? 0, target ?? 0))
      ZStack(alignment: .leading) {
        Capsule().fill(.quaternary).frame(height: 6)
        if let actual, actual.isFinite {
          Capsule().fill(AllocationStyle.holdingColors[0])
            .frame(width: geometry.size.width * max(0, actual) / scale, height: 6)
        }
        if let target, target.isFinite, target >= 0 {
          Rectangle().fill(.secondary).frame(width: 1, height: 12)
            .offset(x: min(geometry.size.width - 1, geometry.size.width * target / scale))
        }
      }.frame(height: geometry.size.height)
    }
  }

  package init(actual: Double? = nil, target: Double? = nil) {
    self.actual = actual
    self.target = target
  }
}
