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
  }

  let lines: [Line]?
  let grossAssets: Decimal?
  let currency: String
  let loading: Bool

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var selection = ChartSelection<String>()
  private let ringHeight: CGFloat = 224

  var body: some View {
    FinancialContent(minHeight: ringHeight) {
      if loading {
        chartLayout {
          LoadingChartRing(height: ringHeight)
        } details: {
          ReportTableLoading(titles: ["Category", "Value", "Share"].map { L10n.text($0) },
            rowCount: 5, rowHeight: 28)
        }
      } else if let lines {
        distribution(lines)
      } else {
        Text(L10n.text("The portfolio valuation is unavailable."))
          .foregroundStyle(.secondary)
          .frame(minHeight: ringHeight)
      }
    }
    .onChange(of: loading) { _, _ in selection.reset() }
    .onChange(of: hidesFinancialValues) { _, _ in selection.reset() }
  }

  @ViewBuilder private func distribution(_ lines: [Line]) -> some View {
    let amounts = lines.compactMap(\.amount)
    let incomplete = grossAssets == nil || amounts.count != lines.count
    let inconsistent = !incomplete && grossAssets.map { abs($0 - amounts.reduce(0, +)) > Decimal(1) / 100 } == true
    let palette = AllocationStyle.holdingColors
    let slices: [AllocationRingChart.Slice] = incomplete || inconsistent ? [] : lines.enumerated().compactMap {
      index, line in
      guard let amount = line.amount, amount > 0 else { return nil }
      let color = line.id == "unassigned" ? AllocationStyle.other : palette[index % palette.count]
      return .init(id: line.id, title: line.name, amount: amount, color: color)
    }
    let total = slices.reduce(Decimal.zero) { $0 + $1.amount }
    let colors = Dictionary(uniqueKeysWithValues: slices.map { ($0.id, $0.color) })

    if slices.isEmpty {
      table(lines, colors: colors, total: total)
    } else {
      chartLayout {
        AllocationRingChart(slices: slices, currency: currency, title: L10n.text("Asset composition"),
          totalLabel: L10n.text("Gross assets"), height: ringHeight, emphasizesTotal: true,
          centerValue: grossAssets.map { estateMoney($0, currency) }, selection: $selection)
      } details: {
        table(lines, colors: colors, total: total)
      }
    }

    if inconsistent {
      note("Classification values do not reconcile with gross assets. Review the assignments.")
    } else if incomplete {
      note("Asset shares are available once all values are known.")
    } else if slices.isEmpty {
      note("No positive values for the chart.")
    } else if amounts.contains(where: { $0 < 0 }) {
      note("Negative balances are included in gross assets. The chart and shares show positive assets.")
    }
  }

  private func note(_ key: String) -> some View {
    Text(L10n.text(key)).font(.caption).foregroundStyle(.secondary)
  }

  private func chartLayout<Plot: View, Details: View>(
    @ViewBuilder plot: () -> Plot, @ViewBuilder details: () -> Details
  ) -> some View {
    let plot = plot().frame(maxWidth: ringHeight)
    let details = details()
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: 18) {
        plot.frame(width: ringHeight)
        Rectangle().fill(WorkbenchStyle.panelBorder)
          .frame(width: 1).frame(maxHeight: .infinity).accessibilityHidden(true)
        details.frame(minWidth: 310, maxWidth: .infinity, alignment: .leading)
      }.fixedSize(horizontal: false, vertical: true)
      VStack(spacing: 12) {
        plot
        details
      }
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

      ForEach(lines) { line in
        Divider().gridCellUnsizedAxes(.horizontal)
        let color = colors[line.id]
        GridRow {
          category(line, color: color, showsMarker: total > 0)
            .padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
          FinancialValue(estateMoney(line.amount, currency))
            .monospacedDigit().fixedSize().padding(.leading, 12)
          FinancialValue(share(line.amount, of: total))
            .monospacedDigit().fixedSize().padding(.leading, 12).padding(.trailing, 6)
        }
        .padding(.vertical, 6)
        .background(selection.value == line.id ? WorkbenchStyle.teal.opacity(0.12) : .clear)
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
