import AppContracts
import AppPresentation
import Charts
import Foundation
import PortfolioCore
import SwiftUI

package struct DashboardReportView: View {
  package let report: DashboardReport
  package let kind: DashboardWidgetKind
  package let configuration: [String: String]
  package let currency: String
  package var compact = false
  package let onSecurity: (String) -> Void

  package var body: some View {
    switch report {
    case .number, .earnings, .chart, .website:
      reportContent
    case .rows where ![.topContributors, .topContributorsReturn, .limitExceeded].contains(kind):
      reportContent
    default:
      FinancialContent { reportContent }
    }
  }

  @ViewBuilder private var reportContent: some View {
    switch report {
    case .number(let value):
      FinancialValue(formatDashboardNumber(value)).font(.title2.weight(.semibold))
        .monospacedDigit()
      if let detail = value.detail {
        FinancialValue(detail).font(.caption).foregroundStyle(.secondary)
      }
    case .rows(let rows):
      if rows.isEmpty {
        Text(L10n.text("No entries in the period.")).font(.caption).foregroundStyle(.secondary)
      }
      ForEach(Array(rows.prefix(compact ? 3 : rows.count).enumerated()), id: \.offset) { _, row in
        HStack(alignment: .firstTextBaseline, spacing: 7) {
          if let id = row.securityId {
            securityLink(row.title, id: id)
              .lineLimit(2).accessibilityHint(L10n.text("Opens the security details"))
          } else {
            Text(row.title).lineLimit(2).help(row.title)
          }
          Spacer()
          FinancialValue(formatDashboardNumber(row.value)).monospacedDigit()
            .lineLimit(1)
        }.font(.subheadline).accessibilityElement(children: .combine)
        if let detail = row.value.detail {
          FinancialValue(detail).font(.caption2).foregroundStyle(.secondary)
        }
      }
    case .chart(let value, let isReturn):
      let height = dashboardChartHeight(configuration["HEIGHT"])
      DashboardSeriesChart(
        output: value, isReturn: isReturn, currency: currency,
        showYAxis: configuration["SHOW_Y_AXIS"]?.lowercased() != "false",
        height: compact ? 55 + height / 3 : height,
        showsMonetaryTrend: kind == .assetChart)
    case .heatmap(let points, let style):
      if points.isEmpty {
        Text(L10n.text("No data to value in this period.")).font(.caption).foregroundStyle(
          .secondary)
      } else {
        let peak = points.map { abs($0.value) }.filter(\.isFinite).max() ?? 0
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 83), spacing: 5)], spacing: 5) {
          ForEach(points) { point in
            ChartHeatmapCell(
              title: point.label,
              value: formatDashboardNumber(
                DashboardNumber(value: point.value, style: style)),
              tint: WorkbenchChartStyle.heatmapTint(point.value, scale: peak),
              caption: point.label)
          }
        }
      }
    case .yearlyHeatmap(let matrix):
      DashboardYearlyHeatmapView(matrix: matrix)
    case .monthlyHeatmap(let matrix):
      DashboardMonthlyHeatmapView(matrix: matrix)
    case .investmentHeatmap(let rows, let currency, let showAverage):
      DashboardInvestmentHeatmapView(rows: rows, currency: currency, showAverage: showAverage)
    case .allocation(let value, let kind):
      DashboardAllocationChart(value: value, kind: kind)
    case .pie(let slices, let currency):
      let chart = slices.enumerated().compactMap { index, slice -> AllocationRingChart.Slice? in
        guard slice.value > 0, let amount = WorkbenchFormat.decimal(String(slice.value)) else {
          return nil
        }
        return AllocationRingChart.Slice(
          id: slice.id, title: slice.name, amount: amount,
          color: WorkbenchChartStyle.seriesColor(at: index))
      }
      if chart.isEmpty {
        Text(L10n.text("No positive positions on the valuation date.")).font(.caption)
          .foregroundStyle(
            .secondary)
      } else {
        AllocationRingChart(
          slices: chart, currency: currency,
          title: L10n.text("Allocation", key: "allocation.breakdown"))
        dashboardRingLegend(chart, currency: currency)
      }
    case .earnings(let months, let currency, let total, let layout, let currentMonth):
      FinancialValue(total.map { WorkbenchFormat.money($0, currency) } ?? "—").font(.headline)
        .monospacedDigit()
      ForEach(months) { month in
        DashboardEarningsMonthView(
          month: month, currency: currency,
          expanded: layout == "EXPAND_ALL"
            || (layout == "EXPAND_CURRENT_MONTH" && month.month == currentMonth))
      }
    case .website(let url):
      Link(destination: url) {
        Label(L10n.text("Open Website in Browser"), systemImage: "arrow.up.right.square")
      }
    case .unavailable(let reason):
      Text(reason).font(.caption).foregroundStyle(.secondary)
    }
  }

  private func securityLink(_ title: String, id: String) -> some View {
    let button = Button(title) { onSecurity(id) }
    #if os(macOS)
    return button.buttonStyle(.link)
    #else
    return button.buttonStyle(.plain).foregroundStyle(.tint)
    #endif
  }

  package init(
    report: DashboardReport, kind: DashboardWidgetKind, configuration: [String: String],
    currency: String, compact: Bool = false, onSecurity: @escaping (String) -> Void
  ) {
    self.report = report
    self.kind = kind
    self.configuration = configuration
    self.currency = currency
    self.compact = compact
    self.onSecurity = onSecurity
  }
}

package struct DashboardEarningsMonthView: View {
  package let month: DashboardEarningsMonth
  package let currency: String
  @State private var expanded: Bool

  package init(month: DashboardEarningsMonth, currency: String, expanded: Bool) {
    self.month = month
    self.currency = currency
    _expanded = State(initialValue: expanded)
  }

  package var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      if month.hasHiddenRows {
        Text(L10n.text("The monthly total includes hidden assets."))
          .font(.caption).foregroundStyle(.secondary)
      }
      ForEach(Array(month.rows.enumerated()), id: \.offset) { _, row in
        HStack {
          Text(row.title).lineLimit(2)
          Spacer()
          FinancialValue(formatDashboardNumber(row.value)).monospacedDigit()
        }.font(.caption)
      }
    } label: {
      HStack {
        Text(month.month)
        Spacer()
        FinancialValue(month.total.map { WorkbenchFormat.money($0, currency) } ?? "—")
          .monospacedDigit()
      }.font(.subheadline)
    }
  }
}

@MainActor
private func dashboardRingLegend(
  _ slices: [AllocationRingChart.Slice], currency: String
) -> some View {
  VStack(alignment: .leading, spacing: 5) {
    ForEach(slices.prefix(10)) { slice in
      HStack(spacing: 6) {
        Circle().fill(slice.color).frame(width: 7, height: 7).accessibilityHidden(true)
        Text(slice.title).lineLimit(1).help(slice.title)
        Spacer(minLength: 5)
        Text(slice.money(currency)).monospacedDigit()
      }.font(.caption)
    }
    if slices.count > 10 {
      Text(L10n.text("%@ additional positions in the chart", String(slices.count - 10))).font(
        .caption2
      )
      .foregroundStyle(.secondary)
    }
  }
}

package struct DashboardAllocationChart: View {
  package let value: TaxonomyAllocation
  package let kind: DashboardWidgetKind
  @State private var selection = ChartSelection<String>()

  private var categories: [CategoryAllocation] { value.items.filter { $0.depth == 1 } }

  package var body: some View {
    let categories = categories
    if categories.isEmpty {
      Text(L10n.text("No categories at the first level.")).font(.caption).foregroundStyle(
        .secondary)
    } else if kind == .rebalancingChart {
      comparison(categories)
    } else {
      let slices = categories.enumerated().compactMap { index, row -> AllocationRingChart.Slice? in
        let source = kind == .targetChart ? row.targetValue : row.actualValue
        guard let amount = WorkbenchFormat.decimal(source), amount > 0 else { return nil }
        return AllocationRingChart.Slice(
          id: row.id, title: row.name, amount: amount,
          color: WorkbenchChartStyle.seriesColor(at: index))
      }
      if slices.isEmpty {
        Text(L10n.text("No positive values for the chart.")).font(.caption).foregroundStyle(
          .secondary)
      } else {
        AllocationRingChart(slices: slices, currency: value.currency, title: kind.label)
        dashboardRingLegend(slices, currency: value.currency)
      }
    }
  }

  private func comparison(_ categories: [CategoryAllocation]) -> some View {
    let rows = categories.filter {
      plotted($0.actualValue) != nil || plotted($0.targetValue) != nil
    }
    let selected = rows.first { $0.id == selection.value }
    let names = Dictionary(rows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    return VStack(alignment: .leading, spacing: 8) {
      if rows.isEmpty {
        Text(L10n.text("No valued categories for the chart."))
          .font(.caption).foregroundStyle(.secondary)
      } else {
        Chart(rows) { row in
          comparisonBar(row, amount: row.actualValue, title: L10n.text("Actual Value"))
          comparisonBar(row, amount: row.targetValue, title: L10n.text("Target Value"))
        }
        .chartForegroundStyleScale(
          [
            L10n.text("Actual Value"): WorkbenchChartStyle.primary,
            L10n.text("Target Value"): WorkbenchChartStyle.muted,
          ])
          .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { tick in
              AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
              AxisValueLabel {
                if let amount = tick.as(Double.self) {
                  Text(
                    amount, format: .number.notation(.compactName).locale(WorkbenchFormat.locale))
                }
              }
            }
          }
          .chartYAxis {
            AxisMarks(position: .leading) { tick in
              AxisValueLabel {
                if let id = tick.as(String.self), let name = names[id] {
                  Text(name).lineLimit(1).frame(maxWidth: 110, alignment: .trailing)
                }
              }
            }
          }
          .chartPointerSelection($selection, axis: .vertical)
          .frame(height: min(340, max(120, CGFloat(rows.count) * 32)))
          .accessibilityLabel(L10n.text("Comparison of actual and target values"))
        ChartDetailStrip(
          title: selected?.name,
          values: selected.map {
            [
              ChartDetailValue(
                label: L10n.text("Actual Value"),
                value: WorkbenchFormat.money($0.actualValue, value.currency),
                color: WorkbenchChartStyle.primary),
              ChartDetailValue(
                label: L10n.text("Target Value"),
                value: WorkbenchFormat.money($0.targetValue, value.currency),
                color: WorkbenchChartStyle.muted),
            ]
          } ?? [])
      }
    }.onChange(of: rows.map(\.id)) { _, _ in selection.reset() }
  }

  @ChartContentBuilder private func comparisonBar(
    _ row: CategoryAllocation, amount: String?, title: String
  ) -> some ChartContent {
    if let number = plotted(amount) {
      BarMark(
        x: .value(L10n.text("Market Value"), number), y: .value(L10n.text("Category"), row.id)
      )
      .foregroundStyle(by: .value(L10n.text("Series"), title))
      .position(by: .value(L10n.text("Series"), title))
      .cornerRadius(3)
      .opacity(selection.value == nil || selection.value == row.id ? 1 : 0.35)
      .accessibilityLabel("\(row.name), \(title)")
      .accessibilityValue(WorkbenchFormat.money(amount, value.currency))
    }
  }

  private func plotted(_ amount: String?) -> Double? {
    guard let value = amount.flatMap(Double.init), value.isFinite else { return nil }
    return value
  }

  package init(value: TaxonomyAllocation, kind: DashboardWidgetKind) {
    self.value = value
    self.kind = kind
  }
}
