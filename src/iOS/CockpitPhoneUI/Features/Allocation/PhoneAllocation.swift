import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneAllocation: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var showsClassifications: Bool
  @Binding var taxonomy: String
  @State private var currency = ""
  @State private var completed: ClassificationQuery?
  @State private var evaluated: Result<TaxonomyAllocation, Error>?
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  let push: (PhoneRoute) -> Void
  private struct ClassificationQuery: Equatable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let id: String
  }
  var body: some View {
    PhoneReportScopeControls(accessibilityID: "phone.allocation.scope") { push(.reportSettings) }
    Picker(L10n.text("View"), selection: $showsClassifications) {
      Text(L10n.text("Market Values")).tag(false)
      Text(L10n.text("Classifications")).tag(true)
    }.pickerStyle(.segmented).labelsHidden()
    if showsClassifications {
      classifications
    } else if let overview = model.overview {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency)),
        second: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency)))
      marketDistribution(overview.holdings)
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
    } else { PhoneReportState() }
  }

  private var classifications: some View {
    let current = model.document.taxonomies.first { $0.id == taxonomy } ?? model.document.taxonomies.first
    var options = model.options
    options.from = options.date
    let query = current.map { ClassificationQuery(stamp: model.stamp, scope: model.reportScopeSelection,
      options: options, id: $0.id) }
    return PhoneSection(L10n.text("Classifications")) {
      if let current {
        let result: Result<TaxonomyAllocation, Error>? = previewsReportLoading ? nil : model.isPreview
          ? query.map { key in Result { try Self.evaluateClassification(key, document: model.document) } }
          : completed == query ? evaluated : nil
        let allocation = result.flatMap { try? $0.get() }
        PhoneCard {
          Picker(L10n.text("Taxonomy"), selection: Binding(get: { current.id }, set: { taxonomy = $0 })) {
            ForEach(model.document.taxonomies) { Text($0.name).tag($0.id) }
          }.padding(13)
          Button(L10n.text("Edit Classification")) { push(.taxonomyEditor(current.id)) }.padding(13)
          DisclosureGroup(L10n.text("Categories and Assignments")) {
            let names = ledgerNames(model.document)
            let invisible = visibility.hiddenSecurityIDs(in: model.document)
              .union(visibility.hiddenPortfolioIDs(in: model.document))
            ForEach(taxonomyNodes(current.root), id: \.0.id) { category, depth in
              PhoneRow(title: category.name, symbol: "folder").padding(.leading, CGFloat(min(4, depth)) * 8)
              ForEach(category.assignments.filter { !invisible.contains($0.vehicleId) }, id: \.vehicleId) { assignment in
                let percent = WorkbenchFormat.decimal(assignment.weight).map { NSDecimalNumber(decimal: $0).doubleValue / 100 }
                PhoneRow(title: names[assignment.vehicleId] ?? assignment.vehicleId,
                  value: WorkbenchFormat.percent(percent), sensitive: false).padding(.leading, CGFloat(min(5, depth + 1)) * 8)
              }
            }
          }.padding(13)
        }
        if result == nil || allocation != nil {
          ForEach([false, true], id: \.self) { target in
            PhoneSection(L10n.text(target ? "Desired Distribution" : "Current Distribution")) {
              PhoneCard {
                TaxonomyDistributionChart(
                  allocation: allocation, taxonomy: current, isTarget: target).padding(13)
              }
            }
          }
        }
        if case .success(let allocation) = result {
          PhoneCard {
            ForEach(allocation.items) { item in
              DisclosureGroup {
                FinancialContent(minHeight: 48) {
                  PhoneRow(title: L10n.text("Actual Value"), detail: WorkbenchFormat.percent(item.actualPercent),
                    value: WorkbenchFormat.money(item.actualValue, allocation.currency))
                  PhoneRow(title: L10n.text("Target Value"), detail: WorkbenchFormat.percent(item.targetPercent),
                    value: WorkbenchFormat.money(item.targetValue, allocation.currency))
                  let points = TaxonomyDistribution.percentagePointDifference(item)
                  PhoneRow(title: L10n.text("Deviation"), detail: points.map {
                    L10n.text("%@ pp", $0.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale)))
                  }, value: WorkbenchFormat.money(item.difference, allocation.currency))
                  if let difference = WorkbenchFormat.decimal(item.difference), difference != 0 {
                    PhoneRow(title: L10n.text("Adjustment to Target"),
                      detail: L10n.text(difference < 0 ? "Add to target" : "Reduce to target"),
                      value: WorkbenchFormat.money(NSDecimalNumber(decimal: abs(difference)).stringValue, allocation.currency))
                  }
                }
              } label: {
                PhoneRow(title: item.name,
                  detail: hidden ? nil : L10n.text("Target: %@", WorkbenchFormat.percent(item.targetPercent)),
                  value: WorkbenchFormat.percent(item.actualPercent))
              }.padding(.leading, CGFloat(min(4, item.depth)) * 8).padding(.trailing, 13)
            }
          }
          DataWarnings(title: L10n.text("Classification Notes"), messages: allocation.warnings)
        } else if case .failure(let error) = result {
          DataWarnings(title: L10n.text("Could Not Calculate Allocation"), messages: [error.localizedDescription])
        } else {
          PhoneCard {
            ForEach(0..<taxonomyNodes(current.root).count, id: \.self) { _ in
              HStack {
                LoadingBar(width: 122)
                Spacer()
                LoadingBar(width: 68)
              }
                .padding(13)
            }
          }
          .accessibilityRepresentation { Text(L10n.text("Calculating…")) }
        }
        if model.reportScopeSelection == .client {
          PhoneAction(title: L10n.text("Rebalancing"), symbol: "scale.3d", prominent: false) { push(.rebalancing) }
        } else {
          Label(L10n.text("Select the entire portfolio to rebalance it."), systemImage: "info.circle")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      PhoneAction(title: L10n.text("New Classification"), symbol: "plus", prominent: false) { push(.taxonomyEditor(nil)) }
    }.task(id: query) {
      guard !model.isPreview, let query else { return }
      let document = model.document
      do {
        let allocation = try await calculateReport { try Self.evaluateClassification(query, document: document) }
        guard !Task.isCancelled else { return }
        evaluated = .success(allocation)
      } catch {
        guard !Task.isCancelled else { return }
        evaluated = .failure(error)
      }
      completed = query
    }
  }

  nonisolated private static func evaluateClassification(_ query: ClassificationQuery,
                                                          document: PortfolioDocument) throws -> TaxonomyAllocation {
    let context = try query.scope.prepare(in: document, options: query.options)
    return try calculateTaxonomyAllocation(context.document, taxonomyId: query.id, options: context.options)
  }

  private func marketDistribution(_ allHoldings: [Holding]) -> some View {
    let holdings = visibility.visibleHoldings(allHoldings, in: model.document)
    let currencies = Set(holdings.map(\.currency)).sorted()
    let base = model.document.baseCurrency
    let selected = currencies.contains(currency) ? currency : currencies.contains(base) ? base : currencies.first ?? base
    let amounts = holdings.filter { $0.currency == selected }.reduce(into: [String: Decimal]()) { grouped, holding in
      guard let value = WorkbenchFormat.decimal(holding.value), value > 0 else { return }
      grouped[holding.securityId, default: 0] += value
    }
    let rows = amounts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    let featured = rows.prefix(AllocationStyle.holdingColors.count)
    let remaining = rows.dropFirst(featured.count).reduce(Decimal.zero) { $0 + $1.value }
    let slices = featured.enumerated().map { index, row in
      AllocationRingChart.Slice(id: row.key, title: model.security(row.key)?.name ?? row.key,
        amount: row.value, color: AllocationStyle.holdingColors[index])
    }
    let other = AllocationRingChart.Slice(id: "", title: L10n.text("Other Holdings"), amount: remaining,
      color: AllocationStyle.other)
    let names = ledgerNames(model.document)
    let visibleRows = hidden ? rows.sorted { (names[$0.key] ?? $0.key).localizedStandardCompare(names[$1.key] ?? $1.key) == .orderedAscending } : rows
    return PhoneSection(L10n.text("Market Value Distribution")) {
      PhoneCard {
        if currencies.count > 1 {
          Picker(L10n.text("Quote currency"), selection: Binding(get: { selected }, set: { currency = $0 })) {
            ForEach(currencies, id: \.self) { Text($0).tag($0) }
          }.padding(13)
        }
        if rows.isEmpty {
          EmptyPanel(L10n.text("No Valued Holdings"),
            L10n.text("This allocation requires securities with a positive market value."), symbol: "chart.pie")
        } else {
          AllocationRingChart(slices: remaining > 0 ? slices + [other] : slices, currency: selected,
            title: L10n.text("Donut chart of market value allocation"), totalLabel: L10n.text("Total Market Value"),
            height: 224, emphasizesTotal: true).padding(12)
        }
        ForEach(visibleRows, id: \.key) { row in
          Button { push(.security(row.key)) } label: {
            PhoneRow(title: names[row.key] ?? row.key,
              value: row.value.formatted(.currency(code: selected).locale(WorkbenchFormat.locale)), next: true)
          }.buttonStyle(.plain)
        }
      }
    }
  }
}
