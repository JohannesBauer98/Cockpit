import AppContracts
import AppPresentation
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

package struct TaxonomyDistributionChart: View {
  package let allocation: TaxonomyAllocation?
  package let taxonomy: Taxonomy
  package var isTarget = false
  private let compact: Bool
  private var ringHeight: CGFloat { compact ? 192 : 244 }

  // Leave room for a possible target remainder and notice.
  private var chartAreaHeight: CGFloat {
    compact ? ringHeight + CGFloat(taxonomy.root.children.count + 1) * 30
      : max(ringHeight, CGFloat(taxonomy.root.children.count + 1) * 28 + 44)
  }

  package var body: some View {
    if let allocation {
      let distribution =
        isTarget
        ? TaxonomyDistribution(target: taxonomy)
        : TaxonomyDistribution(
          allocation,
          hasOverlappingAssignments: TaxonomyDistribution.hasOverlappingAssignments(taxonomy.root))
      FinancialContent(minHeight: chartAreaHeight) {
        if distribution.canChart {
          layout {
            ring(distribution, currency: allocation.currency)
          } legend: {
            legend(distribution)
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
        if !isTarget, !allocation.unassignedPositions.isEmpty {
          Divider().padding(.vertical, 8)
          TaxonomyUnassignedDisclosure(allocation: allocation,
            hasDirectRootAssignments: !taxonomy.root.assignments.isEmpty)
            .id(taxonomy.id)
        }
      }
    } else {
      layout {
        LoadingChartRing(height: ringHeight)
      } legend: {
        VStack(alignment: .leading, spacing: compact ? 0 : 12) {
          ForEach(0..<max(1, taxonomy.root.children.count), id: \.self) { row in
            if compact && row > 0 { Divider() }
            HStack(spacing: 8) {
              Circle().fill(Color.secondary.opacity(0.19)).frame(width: 9, height: 9)
              LoadingBar(width: 104)
              Spacer(minLength: 8)
              LoadingBar(width: 32)
            }.frame(height: compact ? 31 : 16)
          }
        }
      }
      .accessibilityRepresentation { Text(L10n.text("Calculating Chart")) }
    }
  }

  @ViewBuilder private func layout<Ring: View, Legend: View>(ring: () -> Ring, legend: () -> Legend) -> some View {
    if compact {
      VStack(spacing: 12) {
        ring().frame(maxWidth: 212)
        legend()
      }
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 18) {
          ring().frame(width: 210)
          legend().frame(minWidth: 170)
        }
        .frame(minHeight: chartAreaHeight)
        VStack(spacing: 16) {
          ring().frame(maxWidth: 224)
          legend()
        }
      }
    }
  }

  private func ring(_ distribution: TaxonomyDistribution, currency: String) -> some View {
    AllocationRingChart(
      slices: distribution.segments.filter { $0.value > 0 }.map {
        AllocationRingChart.Slice(id: $0.id, title: $0.name, amount: $0.value, color: $0.color)
      }, currency: currency,
      title: isTarget ? L10n.text("Desired Distribution") : L10n.text("Current Distribution"),
      totalLabel: isTarget ? L10n.text("Target Weight Assigned") : L10n.text("Portfolio Value", key: compact ? "allocation.portfolioValue" : nil),
      height: ringHeight, emphasizesTotal: true, displaysPercentages: isTarget,
      centerValue: distribution.assignedTargetWeight.map {
        WorkbenchFormat.percent(NSDecimalNumber(decimal: $0).doubleValue)
      })
  }

  private func legend(_ distribution: TaxonomyDistribution) -> some View {
    VStack(alignment: .leading, spacing: compact ? 0 : 12) {
      ForEach(distribution.segments) { segment in
        if compact && segment.id != distribution.segments.first?.id { Divider() }
        HStack(spacing: 8) {
          Circle().fill(segment.color).frame(width: 9, height: 9).accessibilityHidden(true)
          Text(segment.name).lineLimit(compact ? nil : 2).help(segment.name)
          Spacer(minLength: 8)
          Text(
            WorkbenchFormat.percent(
              distribution.total.map {
                NSDecimalNumber(decimal: segment.value / $0 * 100).doubleValue
              }
            )
          ).monospacedDigit().fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, compact ? 6 : 0)
        .font(.subheadline).accessibilityElement(children: .combine)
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

  package init(allocation: TaxonomyAllocation?, taxonomy: Taxonomy, isTarget: Bool = false,
               compact: Bool = false) {
    self.allocation = allocation
    self.taxonomy = taxonomy
    self.isTarget = isTarget
    self.compact = compact
  }
}

private struct TaxonomyUnassignedDisclosure: View {
  let allocation: TaxonomyAllocation
  let hasDirectRootAssignments: Bool
  @Environment(\.previewsExpandedUnassignedPositions) private var previewsExpanded
  @State private var expanded = false

  private var share: Double? {
    guard let value = WorkbenchFormat.decimal(allocation.unassignedValue),
      let total = WorkbenchFormat.decimal(allocation.totalValue), total != 0 else { return nil }
    return NSDecimalNumber(decimal: value / total * 100).doubleValue
  }

  var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: 8) {
        if hasDirectRootAssignments {
          Text(L10n.text("The chart also groups positions assigned directly to the top level under Other."))
            .font(.caption).foregroundStyle(.secondary)
        }
        ForEach(allocation.unassignedPositions) { position in
          Divider()
          positionRow(position)
        }
      }.padding(.top, 6)
    } label: {
      HStack(spacing: 8) {
        Text(L10n.text("Unassigned Positions")).fontWeight(.semibold)
        Spacer(minLength: 0)
        if let share {
          Text(WorkbenchFormat.percent(share)).monospacedDigit()
            .fixedSize(horizontal: true, vertical: false)
        }
      }
      .font(.subheadline)
      .padding(.vertical, 4)
    }
    .accessibilityIdentifier("allocation.unassignedPositions")
    .onAppear { if previewsExpanded { expanded = true } }
  }

  private func positionRow(_ position: UnassignedTaxonomyPosition) -> some View {
    let type = L10n.text(position.kind == .account ? "Account" : "Security")
    let percent = WorkbenchFormat.decimal(position.remainingWeight)
      .map { NSDecimalNumber(decimal: $0 / 100).doubleValue }
    return HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text(position.name).font(.subheadline)
        Text(L10n.text("%@ · %@ unassigned", type, WorkbenchFormat.percent(percent)))
          .font(.caption).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      Text(WorkbenchFormat.money(position.value, allocation.currency))
        .font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("allocation.unassigned.\(position.id)")
  }
}

private enum ExpandedUnassignedPositionsPreview: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  package var previewsExpandedUnassignedPositions: Bool {
    get { self[ExpandedUnassignedPositionsPreview.self] }
    set { self[ExpandedUnassignedPositionsPreview.self] = newValue }
  }
}
