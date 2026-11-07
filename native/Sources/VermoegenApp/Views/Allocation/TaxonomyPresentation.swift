import Foundation
import PortfolioCore
import SwiftUI

/// A chart-only partition of the existing report. Never recomputes valuations or targets.
struct TaxonomyDistribution {
  struct Segment: Identifiable {
    let id: String
    let name: String
    let value: Decimal
    let colorIndex: Int?
    var color: Color {
      colorIndex.map { AllocationStyle.holdingColors[$0 % AllocationStyle.holdingColors.count] }
        ?? AllocationStyle.other
    }
  }

  let segments: [Segment]
  let total: Decimal?
  let categoryCount: Int
  let canChart: Bool

  init(_ allocation: TaxonomyAllocation, hasOverlappingAssignments: Bool = false) {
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
    var parts = categories.enumerated().compactMap { index, row -> Segment? in
      guard values[index] > 0 else { return nil }
      return Segment(id: row.id, name: row.name, value: values[index], colorIndex: index)
    }.sorted { $0.value == $1.value ? $0.id < $1.id : $0.value > $1.value }
    let remainder = total - values.reduce(0, +)
    let grouped = parts.dropFirst(4).reduce(remainder) { $0 + $1.value }
    parts = Array(parts.prefix(4))
    if grouped > 0 {
      parts.append(
        Segment(
          id: "distribution-other", name: L10n.text("Other / Unassigned"), value: grouped,
          colorIndex: nil))
    }
    segments = parts
    canChart = !parts.isEmpty
  }

  static func hasOverlappingAssignments(_ root: Classification) -> Bool {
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

  static func percentagePointDifference(_ row: CategoryAllocation) -> Double? {
    guard let actual = row.actualPercent, let target = row.targetPercent,
      actual.isFinite, target.isFinite
    else { return nil }
    return actual - target
  }

  static func colorIndex(_ row: CategoryAllocation, in items: [CategoryAllocation]) -> Int? {
    var index = -1
    for item in items {
      if item.depth == 1 { index += 1 }
      if item.id == row.id { return index >= 0 && item.depth > 0 ? index : nil }
    }
    return nil
  }
}

struct TaxonomySummary: View {
  let allocation: TaxonomyAllocation

  var body: some View {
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
}

struct TaxonomyDistributionPanel: View {
  let allocation: TaxonomyAllocation
  let taxonomy: Taxonomy

  var body: some View {
    let distribution = TaxonomyDistribution(
      allocation,
      hasOverlappingAssignments: TaxonomyDistribution.hasOverlappingAssignments(taxonomy.root))
    Panel {
      VStack(alignment: .leading, spacing: 16) {
        PanelTitle(L10n.text("Current Distribution"))
        FinancialContent(minHeight: 244) {
          if distribution.canChart {
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 18) {
                ring(distribution).frame(width: 224)
                legend(distribution).frame(minWidth: 170)
              }
              VStack(spacing: 16) {
                ring(distribution).frame(maxWidth: 224)
                legend(distribution)
              }
            }
          } else {
            EmptyPanel(
              L10n.text("Distribution Unavailable"),
              L10n.text(
                "A distribution requires complete, nonnegative category values without overlaps."),
              symbol: "chart.pie"
            )
            .frame(minHeight: 244)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func ring(_ distribution: TaxonomyDistribution) -> some View {
    AllocationRingChart(
      slices: distribution.segments.map {
        AllocationRingChart.Slice(id: $0.id, title: $0.name, amount: $0.value, color: $0.color)
      }, currency: allocation.currency, title: L10n.text("Current Distribution"),
      totalLabel: L10n.text("Portfolio Value"), height: 244, emphasizesTotal: true)
  }

  private func legend(_ distribution: TaxonomyDistribution) -> some View {
    VStack(spacing: 14) {
      ForEach(distribution.segments) { segment in
        HStack(spacing: 8) {
          Circle().fill(segment.color).frame(width: 9, height: 9).accessibilityHidden(true)
          Text(segment.name).lineLimit(2)
          Spacer(minLength: 8)
          Text(
            WorkbenchFormat.percent(
              distribution.total.map {
                NSDecimalNumber(decimal: segment.value / $0 * 100).doubleValue
              }
            )
          ).monospacedDigit().lineLimit(1)
        }.font(.subheadline).accessibilityElement(children: .combine)
      }
    }.frame(maxWidth: .infinity)
  }
}

struct TaxonomyComparison: View {
  let allocation: TaxonomyAllocation
  @State private var availableWidth: CGFloat = 0
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  var body: some View {
    ScrollView(.horizontal) {
      Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 0) {
        GridRow {
          Text(L10n.text("Category"))
            .frame(minWidth: 165, maxWidth: .infinity, alignment: .leading)
          Text(L10n.text("Market Value"))
            .frame(minWidth: 105, maxWidth: .infinity, alignment: .trailing)
            .gridColumnAlignment(.trailing)
          Text(L10n.text("Actual / Target"))
            .frame(minWidth: 270, maxWidth: .infinity, alignment: .leading)
          Text(L10n.text("Deviation"))
            .frame(minWidth: 85, maxWidth: .infinity, alignment: .trailing)
            .gridColumnAlignment(.trailing)
          Text(L10n.text("Adjustment to Target"))
            .frame(minWidth: 180, maxWidth: .infinity, alignment: .trailing)
            .gridColumnAlignment(.trailing)
        }
        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader).padding(.vertical, 10)
        ForEach(allocation.items) { row in
          Divider().gridCellUnsizedAxes(.horizontal)
          GridRow {
            category(row)
            FinancialValue(WorkbenchFormat.money(row.actualValue, allocation.currency))
              .monospacedDigit().lineLimit(1)
            weights(row)
            FinancialValue(pointLabel(row)).monospacedDigit().lineLimit(1)
              .foregroundStyle(deviationColor(row))
              .help(L10n.text("Deviation in percentage points"))
            adjustment(row).monospacedDigit().lineLimit(1)
          }
          .font(.subheadline).fontWeight(row.depth == 0 ? .semibold : .regular)
          .padding(.vertical, 8)
          .accessibilityElement(children: .combine)
        }
      }.frame(minWidth: availableWidth, alignment: .leading)
    }
    .background {
      GeometryReader { geometry in
        Color.clear
          .onAppear { availableWidth = geometry.size.width }
          .onChange(of: geometry.size.width) { _, width in availableWidth = width }
      }
    }
    HStack(spacing: 16) {
      Label(L10n.text("Actual Weight"), systemImage: "minus")
        .foregroundStyle(AllocationStyle.accent)
      Label(L10n.text("Target Weight"), systemImage: "line.diagonal")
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

  private func weights(_ row: CategoryAllocation) -> some View {
    HStack(spacing: 12) {
      HStack(spacing: 4) {
        FinancialValue(WorkbenchFormat.percent(row.actualPercent))
          .frame(width: 70, alignment: .trailing)
        Text("/").foregroundStyle(.tertiary)
        FinancialValue(WorkbenchFormat.percent(row.targetPercent)).foregroundStyle(.secondary)
          .frame(width: 70, alignment: .trailing)
      }.monospacedDigit().lineLimit(1)
      if !hidesFinancialValues {
        TaxonomyWeightBar(actual: row.actualPercent, target: row.targetPercent)
          .frame(width: 100, height: 12).accessibilityHidden(true)
      }
    }
    .help(
      L10n.text("Target Value") + ": "
        + FinancialVisibility.display(
          WorkbenchFormat.money(row.targetValue, allocation.currency), hidden: hidesFinancialValues)
    )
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
      Text(difference < 0 ? L10n.text("Add: %@", amount) : L10n.text("Reduce: %@", amount))
        .foregroundStyle(difference < 0 ? WorkbenchStyle.teal : Color.primary)
    } else {
      Text(row.difference == nil ? "—" : L10n.text("No Adjustment")).foregroundStyle(.secondary)
    }
  }
}

private struct TaxonomyWeightBar: View {
  let actual: Double?
  let target: Double?

  var body: some View {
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
}
