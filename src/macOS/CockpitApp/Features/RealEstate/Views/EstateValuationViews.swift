import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateValuationsPage: View {
  let properties: [RealEstateProperty]
  let document: PortfolioDocument
  let reportKey: EstateReportKey
  let start: String
  let end: String
  let interval: String
  let rows: [EstateRecord]
  let loading: Bool
  let open: (EstateRecord) -> Void
  @Environment(\.previewsReportLoading) private var previewsLoading
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      overview
      historyTable
      trend
    }
  }

  private var overview: some View {
    let groups = EstateValuationGroups(properties, at: reportKey.day)
    var input = document
    input.realEstate = groups.holdings
    let day = reportKey.day
    return EstateCalculatedReport(key: reportKey, document: reportKey.document, interval: "Valuation overview",
      enabled: !groups.holdings.isEmpty && !previewsLoading,
      calculate: { [input] in try RealEstateHoldingsHistory(document: input, through: day, from: day, valueOnly: true) }
    ) { phase in
      let total = phase.value?.points.last?.value
      if groups.construction.isEmpty {
        holdingCard(groups, amount: total, loading: phase.isLoading && !groups.holdings.isEmpty)
      } else {
        WorkbenchColumns(minimumPrimaryWidth: 265, secondaryWidth: 265, equalHeights: true, equalWidths: true) {
          holdingCard(groups, amount: total, loading: phase.isLoading && !groups.holdings.isEmpty)
          constructionCard(groups.latestConstruction)
        }
      }
      if let error = phase.error { EstateReportError(message: error) }
    }
  }

  private func holdingCard(_ groups: EstateValuationGroups, amount: Decimal?, loading: Bool) -> some View {
    let name = groups.holdings.count == 1 ? groups.holdings.first?.name
      : groups.holdings.isEmpty ? nil : L10n.text("%lld properties held", groups.holdings.count)
    let context = groups.holdings.isEmpty
      ? L10n.text(groups.construction.isEmpty ? "No properties in holdings" : "Not yet in holdings")
      : L10n.text("Amounts at the ownership share")
    return EstateValuationCard(title: L10n.text("Market value of holdings"), symbol: "house", amount: amount,
      currency: document.baseCurrency, context: context, name: name,
      valuationDay: groups.latestHolding?.entry.day, loading: loading)
  }

  private func constructionCard(_ latest: EstateValuationChange?) -> some View {
    EstateValuationCard(title: L10n.text("Valuation in construction"), symbol: "hammer",
      amount: latest?.entry.number("amount"), currency: latest?.property.currency ?? document.baseCurrency,
      context: L10n.text(latest == nil ? "No confirmed valuation recorded" : "Before handover"),
      name: latest?.property.name, valuationDay: latest?.entry.day, isConstruction: true)
  }

  private var historyTable: some View {
    let count = rows.count == 1 ? L10n.text("1 valuation") : L10n.text("%lld valuations", rows.count)
    let openRow: ((UUID) -> Void)? = hidden ? nil : { openValuation($0) }
    let actions: (UUID) -> AnyView = { id in
      AnyView(Button(L10n.text("Edit")) { openValuation(id) }
        .estateActionStyle().disabled(hidden))
    }
    return EstateTable(title: L10n.text("Valuation history"),
      headers: ["Property", "Assessed on", "Property market value", "Source"].map { L10n.text($0) },
      rows: rows.map(historyRow), financialColumns: [2], open: openRow, actions: actions,
      loading: loading, emptyMessage: L10n.text("No valuations match this selection"), actionWidth: 96,
      trailingText: loading ? nil : count)
  }

  private func historyRow(_ row: EstateRecord) -> EstateTableRow {
    let owner = row.owner
    let entry = row.entry
    let day = reportKey.day
    let tint: Color = owner.isBeforeHandover(at: day) ? WorkbenchStyle.gold
      : owner.belongsToHoldings(at: day) ? WorkbenchStyle.teal : .secondary
    return EstateTableRow(id: row.id, cells: [
      .init(text: owner.name, label: estateValuationStage(owner, at: day), labelTint: tint),
      .init(text: WorkbenchFormat.dayLabel(entry.day), sortKey: entry.day),
      .money(entry.number("amount"), currency: owner.currency),
      .init(text: valuationSource(entry) ?? L10n.text("No valuation source"))
    ])
  }

  @ViewBuilder private var trend: some View {
    let eligible = properties.filter { property in
      property.belongsToHoldings(at: end) || property.confirmed(.valuation, through: end).contains {
        property.belongsToHoldings(at: $0.day)
      }
    }
    if EstateValuationChange.hasComparableHistory(eligible, from: start, through: end) {
      DisclosureGroup(L10n.text("Market value history")) {
        valuationChart(eligible)
      }.padding(.horizontal, WorkbenchStyle.panelInset)
    }
  }

  private func valuationChart(_ eligible: [RealEstateProperty]) -> some View {
    let key = EstateReportKey(document: reportKey.document, day: end,
      from: start == "0001-01-01" ? nil : start, propertyID: reportKey.propertyID)
    var input = document
    input.realEstate = properties
    let valuationDays = Set(eligible.flatMap { property in
      property.confirmed(.valuation, through: key.day).map(\.day).filter { property.belongsToHoldings(at: $0) }
    })
    return EstateCalculatedReport(key: key, document: key.document, interval: "Valuation history",
      enabled: !previewsLoading,
      calculate: { [input] in try RealEstateHoldingsHistory(document: input, through: key.day, from: key.from, valueOnly: true) }
    ) { phase in
      let points = (phase.value.map { estateHistoryPoints($0, valueOnly: true) } ?? []).map { point in
        var point = point
        point.showsMarker = valuationDays.contains(WorkbenchFormat.iso(point.date))
        return point
      }
      EstateTimeChart(title: L10n.text("Market value history"), subtitle: interval,
        currency: document.baseCurrency, points: points, style: .step, loading: phase.isLoading, failure: phase.error)
    }.padding(.top, 8)
  }

  private func openValuation(_ id: UUID) {
    if let row = rows.first(where: { $0.id == id }) { open(row) }
  }
}

private struct EstateValuationCard: View {
  let title: String
  let symbol: String
  let amount: Decimal?
  let currency: String
  let context: String
  let name: String?
  let valuationDay: String?
  var isConstruction = false
  var loading = false
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 7) {
        HStack(alignment: .center) {
          Text(title).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
          Spacer()
          let tint = isConstruction ? WorkbenchStyle.gold : WorkbenchStyle.teal
          Image(systemName: symbol).foregroundStyle(tint).font(.system(size: 13, weight: .semibold))
            .frame(width: 28, height: 28)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
        }
        LoadingValueLabel(isLoading: loading && !hidden, width: 116, height: 16, loadingLabel: L10n.text("Calculating…")) {
          FinancialValue(estateMoney(amount, currency)).font(.system(size: 28, weight: .semibold))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        if isConstruction {
          Text(context).font(.caption.weight(.medium)).foregroundStyle(WorkbenchStyle.gold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(WorkbenchStyle.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
        } else {
          Text(context).font(.caption).foregroundStyle(.secondary)
        }
        if name != nil || valuationDay != nil {
          Divider()
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
              if let name { Text(name).fontWeight(.medium).fixedSize() }
              Spacer(minLength: 0)
              dateLabel
            }
            VStack(alignment: .leading, spacing: 3) {
              if let name { Text(name).fontWeight(.medium) }
              dateLabel
            }
          }.font(.caption)
        }
      }
      .padding(WorkbenchStyle.panelInset)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  @ViewBuilder private var dateLabel: some View {
    if let valuationDay {
      Text(L10n.text("Assessed on %@", WorkbenchFormat.dayLabel(valuationDay)))
        .foregroundStyle(.secondary).fixedSize()
    }
  }
}
