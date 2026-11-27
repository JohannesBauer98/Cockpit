import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import SwiftUI

struct EstateAssetComposition: View {
  struct Line: Identifiable {
    let id: String
    let name: String
    let amount: Decimal?
    var children: [Line] = []
  }

  private struct Row: Identifiable {
    let line: Line
    let depth: Int
    var id: String { line.id }
  }

  let lines: [Line]?
  let grossAssets: Decimal?
  let currency: String
  let loading: Bool

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var selection = ChartSelection<String>()
  @State private var expanded: Set<String> = []
  private let chartSize: CGFloat = 244
  private let legendWidth: CGFloat = 286

  var body: some View {
    FinancialContent(minHeight: chartSize) {
      VStack(alignment: .leading, spacing: 12) {
        if loading {
          AllocationRingLayout(minimumLegendWidth: legendWidth) {
            LoadingChartRing(height: chartSize)
          } legend: {
            ReportTableLoading(titles: ["Category", "Value", "Share"].map { L10n.text($0) },
              rowCount: 5, rowHeight: 28)
          }
          .accessibilityRepresentation { Text(L10n.text("Calculating Chart")) }
        } else if let lines {
          distribution(lines)
        } else {
          Text(L10n.text("The portfolio valuation is unavailable."))
            .foregroundStyle(.secondary)
            .frame(minHeight: chartSize)
        }
      }
    }
    .onChange(of: loading) { _, _ in selection.reset() }
    .onChange(of: hidesFinancialValues) { _, _ in selection.reset() }
  }

  @ViewBuilder private func distribution(_ lines: [Line]) -> some View {
    let amounts = lines.compactMap(\.amount)
    let incomplete = grossAssets == nil || amounts.count != lines.count
    let inconsistent = !incomplete && grossAssets.map { abs($0 - amounts.reduce(0, +)) > Decimal(1) / 100 } == true
    let orderedLines = incomplete || inconsistent ? lines : lines.enumerated().sorted { lhs, rhs in
      let a = lhs.element.amount ?? 0
      let b = rhs.element.amount ?? 0
      return a == b ? lhs.offset < rhs.offset : a > b
    }.map(\.element)
    let palette = AllocationStyle.holdingColors
    let slices: [AllocationRingChart.Slice] = incomplete || inconsistent ? [] : orderedLines.enumerated().compactMap {
      index, line in
      guard let amount = line.amount, amount > 0 else { return nil }
      let color = line.id == "root" || line.id == "unassigned" ? AllocationStyle.other : palette[index % palette.count]
      return .init(id: line.id, title: line.name, amount: amount, color: color)
    }
    let total = slices.reduce(Decimal.zero) { $0 + $1.amount }
    let colors = Dictionary(uniqueKeysWithValues: slices.map { ($0.id, $0.color) })
    let hasNegative = amounts.contains { $0 < 0 }

    if slices.isEmpty {
      table(lines, colors: colors, total: total)
    } else {
      AllocationRingLayout(minimumLegendWidth: legendWidth) {
        AllocationRingChart(slices: slices, currency: currency, title: L10n.text("Asset composition"),
          totalLabel: L10n.text(hasNegative ? "Positive assets" : "Portfolio Value"),
          height: chartSize, emphasizesTotal: true, selection: $selection)
          .accessibilityIdentifier("estate.overview.composition.ring")
      } legend: {
        table(orderedLines, colors: colors, total: total)
      }
    }

    if inconsistent {
      note("Classification values do not reconcile with gross assets. Review the assignments.")
    } else if incomplete {
      note("Asset shares are available once all values are known.")
    } else if slices.isEmpty {
      note("No positive values for the chart.")
    } else if hasNegative {
      note("Negative balances are included in the totals. Shares are based on positive assets.")
    }
  }

  private func note(_ key: String) -> some View {
    Text(L10n.text(key)).font(.caption).foregroundStyle(.secondary)
  }

  private func visibleRows(_ lines: [Line], depth: Int = 0) -> [Row] {
    lines.flatMap { line in
      let row = Row(line: line, depth: depth)
      return expanded.contains(line.id) ? [row] + visibleRows(line.children, depth: depth + 1) : [row]
    }
  }

  private func table(_ lines: [Line], colors: [String: Color], total: Decimal) -> some View {
    Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
      GridRow {
        Text(L10n.text("Category")).padding(.leading, 6)
        Text(L10n.text("Value")).padding(.leading, 12).gridColumnAlignment(.trailing)
        Text(L10n.text("Share")).padding(.leading, 12).padding(.trailing, 6).gridColumnAlignment(.trailing)
      }
      .font(.caption.weight(.medium))
      .foregroundStyle(.secondary)
      .accessibilityAddTraits(.isHeader)
      .padding(.vertical, 6)

      ForEach(visibleRows(lines)) { row in
        Divider().gridCellUnsizedAxes(.horizontal)
        let line = row.line
        let color = colors[line.id]
        GridRow {
          category(line, color: color, showsMarker: row.depth == 0 && total > 0)
            .padding(.leading, 6 + CGFloat(row.depth) * 14)
            .frame(maxWidth: .infinity, alignment: .leading)
          FinancialValue(estateMoney(line.amount, currency))
            .monospacedDigit().fixedSize().padding(.leading, 12)
          if row.depth == 0 {
            FinancialValue(share(line.amount, of: total))
              .monospacedDigit().fixedSize().padding(.leading, 12).padding(.trailing, 6)
          } else {
            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]).accessibilityHidden(true)
          }
        }
        .padding(.vertical, 6)
        .background(color != nil && selection.value == line.id ? WorkbenchStyle.teal.opacity(0.12) : .clear)
        .onHover { hovering in
          guard color != nil else { return }
          selection.hover(hovering ? line.id : nil)
        }
      }
    }
    .font(.subheadline)
  }

  private func category(_ line: Line, color: Color?, showsMarker: Bool) -> some View {
    HStack(spacing: 6) {
      if !line.children.isEmpty {
        let isExpanded = expanded.contains(line.id)
        Button {
          if isExpanded { expanded.remove(line.id) }
          else { expanded.insert(line.id) }
        } label: {
          Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
            .font(.caption2.weight(.semibold))
            .frame(width: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text(isExpanded ? "Collapse %@" : "Expand %@", line.name))
        .accessibilityValue(L10n.text(isExpanded ? "Expanded" : "Collapsed"))
      } else {
        Color.clear.frame(width: 12, height: 1).accessibilityHidden(true)
      }
      if showsMarker {
        Group {
          if let color { Circle().fill(color) }
          else { Circle().strokeBorder(.secondary, lineWidth: 1) }
        }
        .frame(width: 8, height: 8)
        .accessibilityHidden(true)
      }
      if color != nil {
        Button(line.name) { selection.togglePin(line.id) }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selection.pinnedValue == line.id ? .isSelected : [])
      } else {
        Text(line.name)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func share(_ amount: Decimal?, of total: Decimal) -> String {
    guard let amount, amount >= 0, total > 0 else { return WorkbenchFormat.percent(nil) }
    return WorkbenchFormat.percent(NSDecimalNumber(decimal: amount / total * 100).doubleValue)
  }
}
