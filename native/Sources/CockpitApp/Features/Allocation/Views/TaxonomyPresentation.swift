import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

/// A chart-only partition of scoped actual values or saved top-level target weights.
package struct TaxonomyDistribution {
  package struct Segment: Identifiable {
    package let id: String
    package let name: String
    package let value: Decimal
    package let colorIndex: Int?
    package var color: Color {
      colorIndex.map { AllocationStyle.holdingColors[$0 % AllocationStyle.holdingColors.count] }
        ?? AllocationStyle.other
    }

    package init(id: String, name: String, value: Decimal, colorIndex: Int? = nil) {
      self.id = id
      self.name = name
      self.value = value
      self.colorIndex = colorIndex
    }
  }

  package let segments: [Segment]
  package let total: Decimal?
  package let categoryCount: Int
  package let canChart: Bool
  package let assignedTargetWeight: Decimal?
  package let warning: String?

  package init(_ allocation: TaxonomyAllocation, hasOverlappingAssignments: Bool = false) {
    assignedTargetWeight = nil
    warning = nil
    let categories = allocation.items.filter { $0.depth == 1 }
    categoryCount = categories.count
    total = WorkbenchFormat.decimal(allocation.totalValue)
    let values = categories.compactMap { WorkbenchFormat.decimal($0.actualValue) }
    guard !hasOverlappingAssignments, let total, total > 0, values.count == categories.count,
      values.allSatisfy({ $0 >= 0 }), values.reduce(0, +) <= total
    else {
      segments = []
      canChart = false
      return
    }
    var parts = categories.enumerated().map { index, row in
      Segment(id: row.id, name: row.name, value: values[index], colorIndex: index)
    }
    let remainder = total - values.reduce(0, +)
    if remainder > 0 {
      parts.append(
        Segment(
          id: "distribution-other", name: L10n.text("Other / Unassigned"), value: remainder,
          colorIndex: nil))
    }
    segments = parts
    canChart = !parts.isEmpty
  }

  package init(target taxonomy: Taxonomy) {
    let categories = taxonomy.root.children
    categoryCount = categories.count
    total = 100
    let weights = categories.compactMap { WorkbenchFormat.decimal($0.weight).map { $0 / 100 } }
    guard weights.count == categories.count, weights.allSatisfy({ $0 >= 0 }) else {
      segments = []
      assignedTargetWeight = nil
      canChart = false
      warning = L10n.text("Complete the missing or invalid target weights to display the chart.")
      return
    }
    let assigned = weights.reduce(Decimal.zero, +)
    assignedTargetWeight = assigned
    var parts = categories.enumerated().map { index, category in
      Segment(id: category.id, name: category.name, value: weights[index], colorIndex: index)
    }
    if assigned < 100 {
      let remainder = 100 - assigned
      parts.append(
        Segment(id: "distribution-other", name: L10n.text("Not Yet Allocated"), value: remainder))
      warning = L10n.text(
        "%@ target weight still open",
        WorkbenchFormat.percent(NSDecimalNumber(decimal: remainder).doubleValue))
    } else if assigned > 100 {
      warning = L10n.text(
        "Target weights total %@. Reduce them to 100%% to display the chart.",
        WorkbenchFormat.percent(NSDecimalNumber(decimal: assigned).doubleValue))
    } else {
      warning = nil
    }
    segments = parts
    canChart = assigned <= 100
  }

  package static func hasOverlappingAssignments(_ root: Classification) -> Bool {
    var weights: [String: Decimal] = [:]
    func visit(_ category: Classification) -> Bool {
      for assignment in category.assignments {
        guard let weight = WorkbenchFormat.decimal(assignment.weight), weight >= 0 else {
          return true
        }
        weights[assignment.vehicleId, default: 0] += weight
        if weights[assignment.vehicleId, default: 0] > 10000 { return true }
      }
      return category.children.contains(where: visit)
    }
    return visit(root)
  }

  package static func percentagePointDifference(_ row: CategoryAllocation) -> Double? {
    guard let actual = row.actualPercent, let target = row.targetPercent,
      actual.isFinite, target.isFinite
    else { return nil }
    return actual - target
  }

  package static func colorIndex(_ row: CategoryAllocation, in items: [CategoryAllocation]) -> Int?
  {
    var index = -1
    for item in items {
      if item.depth == 1 { index += 1 }
      if item.id == row.id { return index >= 0 && item.depth > 0 ? index : nil }
    }
    return nil
  }
}

package struct TaxonomySummary: View {
  package let allocation: TaxonomyAllocation

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 20) {
        Text(L10n.text("Total Assets")).foregroundStyle(.secondary)
        amount
        Text(L10n.text("%@ categories", String(distribution.categoryCount)))
          .font(.subheadline).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text(L10n.text("Total Assets")).font(.subheadline).foregroundStyle(.secondary)
        amount
        Text(L10n.text("%@ categories", String(distribution.categoryCount)))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 8)
  }

  private var distribution: TaxonomyDistribution { TaxonomyDistribution(allocation) }
  private var amount: some View {
    FinancialValue(WorkbenchFormat.money(allocation.totalValue, allocation.currency))
      .font(.system(size: 27, weight: .semibold)).monospacedDigit()
  }

  package init(allocation: TaxonomyAllocation) {
    self.allocation = allocation
  }
}

package struct TaxonomyDistributionPanel: View {
  package let allocation: TaxonomyAllocation
  package let taxonomy: Taxonomy
  package var isTarget = false

  // Reserve the same legend space in both cards, including a possible target remainder and notice.
  private var chartAreaHeight: CGFloat {
    max(244, CGFloat(taxonomy.root.children.count + 1) * 28 + 44)
  }

  package var body: some View {
    let distribution =
      isTarget
      ? TaxonomyDistribution(target: taxonomy)
      : TaxonomyDistribution(
        allocation,
        hasOverlappingAssignments: TaxonomyDistribution.hasOverlappingAssignments(taxonomy.root))
    Panel {
      VStack(alignment: .leading, spacing: 16) {
        PanelTitle(
          isTarget ? L10n.text("Desired Distribution") : L10n.text("Current Distribution"),
          isTarget
            ? L10n.text("Your target weights for the top-level categories.")
            : L10n.text("How your assets are allocated today."))
        FinancialContent(minHeight: chartAreaHeight) {
          if distribution.canChart {
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 18) {
                ring(distribution).frame(width: 210)
                legend(distribution).frame(minWidth: 170)
              }
              .frame(minHeight: chartAreaHeight)
              VStack(spacing: 16) {
                ring(distribution).frame(maxWidth: 224)
                legend(distribution)
              }
            }
          } else {
            EmptyPanel(
              L10n.text("Distribution Unavailable"),
              distribution.warning
                ?? L10n.text(
                  "A distribution requires complete, nonnegative category values without overlaps."),
              symbol: "chart.pie"
            )
            .frame(minHeight: chartAreaHeight)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func ring(_ distribution: TaxonomyDistribution) -> some View {
    AllocationRingChart(
      slices: distribution.segments.filter { $0.value > 0 }.map {
        AllocationRingChart.Slice(id: $0.id, title: $0.name, amount: $0.value, color: $0.color)
      }, currency: allocation.currency,
      title: isTarget ? L10n.text("Desired Distribution") : L10n.text("Current Distribution"),
      totalLabel: isTarget ? L10n.text("Target Weight Assigned") : L10n.text("Portfolio Value"),
      height: 244, emphasizesTotal: true, displaysPercentages: isTarget,
      centerValue: distribution.assignedTargetWeight.map {
        WorkbenchFormat.percent(NSDecimalNumber(decimal: $0).doubleValue)
      })
  }

  private func legend(_ distribution: TaxonomyDistribution) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(distribution.segments) { segment in
        HStack(spacing: 8) {
          Circle().fill(segment.color).frame(width: 9, height: 9).accessibilityHidden(true)
          Text(segment.name).lineLimit(2).help(segment.name)
          Spacer(minLength: 8)
          Text(
            WorkbenchFormat.percent(
              distribution.total.map {
                NSDecimalNumber(decimal: segment.value / $0 * 100).doubleValue
              }
            )
          ).monospacedDigit().fixedSize(horizontal: true, vertical: false)
        }.font(.subheadline).accessibilityElement(children: .combine)
      }
      if let warning = distribution.warning {
        Label(warning, systemImage: "info.circle")
          .font(.caption).foregroundStyle(WorkbenchStyle.gold)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(WorkbenchStyle.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
      }
    }.frame(maxWidth: .infinity)
  }

  package init(allocation: TaxonomyAllocation, taxonomy: Taxonomy, isTarget: Bool = false) {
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
