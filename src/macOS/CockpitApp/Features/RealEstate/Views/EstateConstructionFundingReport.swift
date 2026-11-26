import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

private struct EstateConstructionFundingTablePreviewKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  package var previewsEstateConstructionFundingTable: Bool {
    get { self[EstateConstructionFundingTablePreviewKey.self] }
    set { self[EstateConstructionFundingTablePreviewKey.self] = newValue }
  }
}

struct EstateConstructionFundingReport: View {
  let months: [EstateConstructionFundingMonth]
  let currency: String
  let loading: Bool
  let failure: String?
  @Binding var selectedMonth: String?
  let open: (EstateRecord) -> Void

  @State private var chosenPresentation: Presentation?
  @State private var compactTable = false
  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.previewsEstateConstructionFundingTable) private var previewsTable

  private enum Presentation: Hashable { case chart, table }

  private let title = L10n.text("Construction funding by month")
  private let headings = ["Installment planned", "Installment paid", "Closing costs planned", "Draw planned", "Draw confirmed"]
  private let monthWidth: CGFloat = 108
  private let minimumAmountWidth: CGFloat = 74

  private var presentation: Presentation { chosenPresentation ?? (previewsTable ? .table : .chart) }

  private var selected: EstateConstructionFundingMonth? {
    if let selection = months.first(where: { $0.id == selectedMonth }) { return selection }
    if hidden { return months.first }
    return months.last { $0.bookings != nil } ?? months.first { $0.hasActivity } ?? months.first
  }

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        PanelTitle(title: title, subtitle: L10n.text("Purchase installments, closing costs and drawdowns")) {
          Picker(L10n.text("View"), selection: Binding(get: { presentation }, set: { chosenPresentation = $0 })) {
            Label(L10n.text("Chart"), systemImage: "chart.bar.xaxis").tag(Presentation.chart)
            Label(L10n.text("Table"), systemImage: "tablecells").tag(Presentation.table)
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .fixedSize()
        }
        .padding(WorkbenchStyle.panelInset)

        switch presentation {
        case .chart: monthlyChart
        case .table: monthlyTable
        }

        if !hidden, !loading, failure == nil, let selected {
          Divider()
          monthDetails(selected)
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
    .onGeometryChange(for: Bool.self) { $0.size.width < 535 } action: { compactTable = $0 }
  }

  private var monthlyChart: some View {
    let planned = L10n.text("Scheduled purchase payments")
    let paid = L10n.text("Installment paid")
    let drawPlan = L10n.text("Planned drawdowns")
    let confirmed = L10n.text("Confirmed drawdowns")
    let points = months.flatMap { month in
      estatePoints(day: month.end, values: [
        (planned, month.plannedPayments), (paid, month.bookings?.purchases),
        (drawPlan, month.plan?.plannedDrawdowns), (confirmed, month.bookings?.draws),
      ])
    }
    return EstateTimeChart(title: title, subtitle: "", currency: currency,
      points: points, style: .bars,
      periods: .init(ends: months.map(\.end), selected: selected?.id, monthly: true,
        series: [planned, paid, drawPlan, confirmed], unavailable: Set(months.filter(\.incomplete).map(\.end)),
        gapLegend: months.contains(where: \.incomplete) ? L10n.text("Some values are unavailable") : nil,
        seriesColors: [planned: WorkbenchStyle.teal.opacity(0.48), paid: WorkbenchStyle.teal,
          drawPlan: WorkbenchStyle.blue, confirmed: WorkbenchStyle.purple], inspectionLabel: "Plan and actual",
        select: { selectedMonth = $0 }), loading: loading, failure: failure, loadingLegendItems: 4, embedded: true)
  }

  @ViewBuilder private var monthlyTable: some View {
    Divider()
    if loading {
      EstatePendingValues(headings).padding(WorkbenchStyle.panelInset)
    } else if let failure {
      EstateReportError(message: failure).padding(WorkbenchStyle.panelInset)
    } else if let selected {
      if !compactTable { columnHeader }
      ForEach(months.filter { hidden || $0.hasActivity || $0.id == selected.id }) { row in
        Divider()
        monthRow(row, active: row.id == selected.id)
      }
    } else {
      Text(L10n.text("No data for this period")).foregroundStyle(.secondary).padding(WorkbenchStyle.panelInset)
    }
  }

  private var columnHeader: some View {
    HStack(spacing: 2) {
      Text(L10n.text("Month") + " · " + currency).frame(width: monthWidth, alignment: .leading)
      ForEach(headings, id: \.self) { title in
        Text(L10n.text(title)).multilineTextAlignment(.trailing)
          .frame(minWidth: minimumAmountWidth, maxWidth: .infinity, alignment: .trailing)
      }
    }
    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    .padding(.horizontal, WorkbenchStyle.panelInset).padding(.vertical, 8)
    .background(WorkbenchStyle.background.opacity(0.65), in: Rectangle())
    .accessibilityHidden(true)
  }

  private func monthRow(_ row: EstateConstructionFundingMonth, active: Bool) -> some View {
    let values = row.values
    return Button { selectedMonth = row.id } label: {
      Group {
        if compactTable {
          VStack(alignment: .leading, spacing: 6) {
            Text(monthLabel(row.end, abbreviated: false)).fontWeight(.semibold)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
              ForEach(headings.indices, id: \.self) { index in
                GridRow {
                  Text(L10n.text(headings[index])).foregroundStyle(.secondary)
                  amount(values[index], confirmed: index == 1 || index == 4).gridColumnAlignment(.trailing)
                }
              }
            }.font(.caption)
          }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
          HStack(spacing: 2) {
            Text(monthLabel(row.end, abbreviated: true)).fontWeight(active ? .semibold : .regular)
              .frame(width: monthWidth, alignment: .leading)
            ForEach(values.indices, id: \.self) { index in
              amount(values[index], confirmed: index == 1 || index == 4)
                .frame(minWidth: minimumAmountWidth, maxWidth: .infinity, alignment: .trailing)
            }
          }.font(.caption)
        }
      }
      .padding(.horizontal, WorkbenchStyle.panelInset).padding(.vertical, 8)
      .background(active ? WorkbenchStyle.teal.opacity(0.11) : Color.clear, in: Rectangle())
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(monthLabel(row.end, abbreviated: false)))
    .accessibilityValue(Text(hidden ? L10n.text("Values hidden") : zip(headings, values).map { title, value in
      L10n.text(title) + " " + estateMoney(value, currency)
    }.joined(separator: ", ")))
    .accessibilityAddTraits(active ? .isSelected : [])
  }

  private func amount(_ value: Decimal?, confirmed: Bool) -> some View {
    FinancialValue(value?.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale)) ?? "—")
      .monospacedDigit().lineLimit(1).minimumScaleFactor(0.76)
      .foregroundStyle(confirmed && value != nil && !hidden ? WorkbenchStyle.teal : Color.primary)
  }

  private func monthDetails(_ month: EstateConstructionFundingMonth) -> some View {
    let values = month.values
    let visibleValues = values.indices.filter { (values[$0] ?? 0) != 0 }
    return VStack(alignment: .leading, spacing: 8) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
          monthHeading(month)
          monthValues(month, indices: visibleValues)
        }
        VStack(alignment: .leading, spacing: 8) {
          monthHeading(month)
          VStack(alignment: .leading, spacing: 5) {
            monthValues(month, indices: visibleValues)
          }
        }
      }
      if month.incomplete {
        Label(L10n.text("Some values are unavailable"), systemImage: "exclamationmark.triangle")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(WorkbenchStyle.panelInset)
    .background(WorkbenchStyle.background.opacity(0.36), in: Rectangle())
  }

  private func monthHeading(_ month: EstateConstructionFundingMonth) -> some View {
    HStack(spacing: 6) {
      Text(monthLabel(month.end, abbreviated: false))
        .font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
      if let bookings = month.bookings {
        MoreActionsMenu(L10n.text("Recorded payments")) {
          ForEach(bookings.records) { row in
            let title = row.relation.map { row.entry.name + " · " + $0.name } ?? row.entry.name
            Button(title) { open(row) }
          }
        }
      }
    }
    .fixedSize()
  }

  @ViewBuilder private func monthValues(_ month: EstateConstructionFundingMonth, indices: [Int]) -> some View {
    let values = month.values
    if indices.isEmpty, !month.incomplete {
      Text(L10n.text("No recorded payments in this period")).foregroundStyle(.secondary)
    }
    ForEach(indices, id: \.self) { index in
      HStack(spacing: 6) {
        Text(L10n.text(headings[index])).foregroundStyle(.secondary)
        FinancialValue(estateMoney(values[index], currency)).fontWeight(.semibold).monospacedDigit()
      }
      .font(.caption)
      .fixedSize()
      .accessibilityElement(children: .combine)
    }
  }

  private func monthLabel(_ day: String, abbreviated: Bool) -> String {
    WorkbenchFormat.day(day)?.formatted(.dateTime.month(abbreviated ? .abbreviated : .wide).year()
      .locale(AppLanguage.current.locale)) ?? day
  }
}
