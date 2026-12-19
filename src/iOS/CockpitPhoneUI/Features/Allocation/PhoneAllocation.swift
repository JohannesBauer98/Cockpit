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
  @State private var sort = MarketSort.marketValue
  @State private var ascending = false
  @State private var showsTargetDistribution = false

  private enum MarketSort: String, CaseIterable, Identifiable {
    case security = "Security", marketValue = "Market Value", share = "Share"
    var id: Self { self }
  }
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
    PhoneReportScopeControls(accessibilityID: "phone.allocation.scope", appearance: .toolbar) {
      push(.reportSettings)
    }
    PhoneSegmentedControl(title: L10n.text("View"), options: [false, true],
      selection: $showsClassifications, subdued: true) { L10n.text($0 ? "Classifications" : "Market Values") }
      .accessibilityIdentifier("phone.allocation.presentation")
      .phoneTourTarget(.analysis)
    if showsClassifications {
      classifications
    } else if let overview = model.overview, !previewsReportLoading {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency)),
        second: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency)))
      marketDistribution(overview.holdings)
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
    } else if model.reporting || previewsReportLoading {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Securities"), value: "", isLoading: true),
        second: PhoneMetric(title: L10n.text("Cash"), value: "", isLoading: true))
      PhoneCard {
        marketHeader(canSort: false)
        LoadingChartRing(height: 224).padding(12)
          .accessibilityRepresentation { Text(L10n.text("Calculating Chart")) }
        PhoneLoadingRows(count: 6)
      }
    } else { PhoneReportState() }
  }

  private var classifications: some View {
    let current = model.document.taxonomies.first { $0.id == taxonomy } ?? model.document.taxonomies.first
    var options = model.options
    options.from = options.date
    let query = current.map { ClassificationQuery(stamp: model.stamp, scope: model.reportScopeSelection,
      options: options, id: $0.id) }
    return VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
      if let current {
        let result: Result<TaxonomyAllocation, Error>? = previewsReportLoading ? nil : model.isPreview
          ? query.map { key in Result { try Self.evaluateClassification(key, document: model.document) } }
          : completed == query ? evaluated : nil
        let allocation = result.flatMap { try? $0.get() }
        PhoneCard {
          VStack(alignment: .leading, spacing: 8) {
            let title = L10n.text(showsTargetDistribution ? "Desired Distribution" : "Current Distribution")
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 10) {
                PhonePanelHeading(title: title).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                classificationPicker(current).fixedSize(horizontal: true, vertical: false)
              }
              VStack(alignment: .leading, spacing: 0) {
                PhonePanelHeading(title: title)
                classificationPicker(current)
              }
            }
            PhoneSegmentedControl(title: L10n.text("Distribution"), options: [false, true],
              selection: $showsTargetDistribution, subdued: true) {
              L10n.text($0 ? "Target" : "Actual", key: $0 ? "allocation.target" : "allocation.actual")
            }
            .frame(maxWidth: 220)
            .accessibilityIdentifier("phone.allocation.distribution-mode")
            if result == nil || allocation != nil {
              TaxonomyDistributionChart(allocation: allocation, taxonomy: current, isTarget: showsTargetDistribution,
                compact: true)
                .id(showsTargetDistribution)
                .accessibilityIdentifier("phone.allocation.distribution-chart")
            } else if case .failure(let error) = result {
              DataWarnings(title: L10n.text("Could Not Calculate Allocation"), messages: [error.localizedDescription])
            }
          }.padding(.horizontal, 13).padding(.vertical, 8)
        }
        PhoneCard {
          PhoneRowLink(title: L10n.text("Edit Classification"), symbol: "pencil") {
            push(.taxonomyEditor(current.id))
          }
          Divider().padding(.leading, 54)
          DisclosureGroup {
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
          } label: {
            PhoneRow(title: L10n.text("Categories and Assignments"), symbol: "square.stack.3d.up")
          }.padding(.trailing, 13)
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
        } else if result == nil {
          PhoneCard {
            PhoneLoadingRows(count: taxonomyNodes(current.root).count)
          }
          .accessibilityHidden(true)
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

  private func classificationPicker(_ current: Taxonomy) -> some View {
    Menu {
      ForEach(model.document.taxonomies) { option in
        Button { taxonomy = option.id } label: {
          if current.id == option.id { Label(option.name, systemImage: "checkmark") }
          else { Text(option.name) }
        }
      }
    } label: {
      PhoneChoiceLabel(title: current.name, font: .subheadline)
    }
    .accessibilityLabel(L10n.text("Classification")).accessibilityValue(current.name)
    .accessibilityIdentifier("phone.allocation.classification")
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
    let total = rows.reduce(Decimal.zero) { $0 + $1.value }
    let effectiveSort = hidden ? .security : sort
    let effectiveAscending = hidden ? true : ascending
    let visibleRows = rows.sorted { lhs, rhs in
      if effectiveSort != .security, lhs.value != rhs.value {
        return effectiveAscending ? lhs.value < rhs.value : lhs.value > rhs.value
      }
      let comparison = (names[lhs.key] ?? lhs.key).localizedStandardCompare(names[rhs.key] ?? rhs.key)
      if comparison == .orderedSame { return lhs.key < rhs.key }
      return effectiveSort == .security && !effectiveAscending
        ? comparison == .orderedDescending : comparison == .orderedAscending
    }

    return PhoneCard {
      marketHeader(canSort: !rows.isEmpty)
      if currencies.count > 1 {
        Picker(L10n.text("Quote currency"), selection: Binding(get: { selected }, set: { currency = $0 })) {
          ForEach(currencies, id: \.self) { Text($0).tag($0) }
        }.phoneControlRow()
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
          let percentage = NSDecimalNumber(decimal: row.value / total * 100).doubleValue
          PhoneRow(title: names[row.key] ?? row.key,
            detail: hidden ? nil : WorkbenchFormat.percent(percentage),
            value: row.value.formatted(.currency(code: selected).locale(WorkbenchFormat.locale)), next: true)
        }.buttonStyle(.plain)
      }
    }
  }

  private func marketHeader(canSort: Bool) -> some View {
    let title = L10n.text("Market Value Distribution")
    return Group {
      if canSort {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) {
            PhonePanelHeading(title: title).fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            marketSortMenu.fixedSize(horizontal: true, vertical: false)
          }
          VStack(alignment: .leading, spacing: 6) {
            PhonePanelHeading(title: title)
            marketSortMenu
          }
        }
      } else {
        PhonePanelHeading(title: title)
      }
    }.padding(.horizontal, 13).padding(.top, 6)
  }

  private var marketSortMenu: some View {
    Menu {
      Picker(L10n.text("Sort by"), selection: Binding(get: { hidden ? .security : sort }, set: { sort = $0 })) {
        ForEach(hidden ? [MarketSort.security] : MarketSort.allCases) {
          Text(L10n.text($0.rawValue)).tag($0)
        }
      }
      Toggle(L10n.text("Ascending"), isOn: $ascending)
    } label: {
      PhoneCompactLabel(title: L10n.text("Sort by"), symbol: "arrow.up.arrow.down",
        compact: true, menuChevron: true)
    }
    .accessibilityIdentifier("phone.allocation.sort")
    .disabled(hidden)
  }
}
