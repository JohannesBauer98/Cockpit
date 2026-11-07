import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct AllocationPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let onSecurity: (String) -> Void
  @State private var mode = "market"
  @State private var currency = ""
  @State private var taxonomyId = ""
  @State private var editor: EditableItem<Taxonomy>?
  @State private var allocation: TaxonomyAllocation?
  @State private var completed: AnalysisKey?
  @State private var allocationError: String?
  @State private var marketOrder: [TableColumnSort<Share>] = []
  @State private var privateMarketOrder: [TableColumnSort<Share>] = []

  private struct Share: Identifiable {
    let id: String
    let name: String
    var value: Decimal
  }

  package var body: some View {
    PageTitle(
      L10n.text("Allocation"),
      L10n.text("Market value allocation and classifications of your assets.")
    )
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 16) {
        modePicker
        Spacer(minLength: 12)
        ReportScopePicker(model: model)
      }
      VStack(alignment: .leading, spacing: 10) {
        modePicker
        ReportScopePicker(model: model)
      }
    }
    .tint(AllocationStyle.accent)
    if mode == "market" { marketPanel } else { taxonomyPanel }
  }

  private var modePicker: some View {
    Picker(L10n.text("View"), selection: $mode) {
      Text(L10n.text("Market Values")).tag("market")
      Text(L10n.text("Classifications")).tag("taxonomy")
    }.pickerStyle(.segmented).labelsHidden().frame(width: 255)
  }

  private var marketPanel: some View {
    let holdings = visibility.visibleHoldings(model.overview?.holdings ?? [], in: model.document)
    let currencies = Set(holdings.map(\.currency)).sorted()
    let selected =
      currencies.contains(currency)
      ? currency
      : (currencies.contains(model.document.baseCurrency)
        ? model.document.baseCurrency : currencies.first ?? model.document.baseCurrency)
    let grouped = holdings.filter { $0.currency == selected }.reduce(into: [String: Share]()) {
      values, holding in
      guard let value = WorkbenchFormat.decimal(holding.value), value > 0 else { return }
      values[
        holding.securityId, default: Share(id: holding.securityId, name: holding.name, value: 0)
      ].value += value
    }.values.sorted { $0.value == $1.value ? $0.id < $1.id : $0.value > $1.value }
    let rows =
      hidesFinancialValues
      ? grouped.sorted { left, right in
        let order = left.name.localizedStandardCompare(right.name)
        return order == .orderedSame ? left.id < right.id : order == .orderedAscending
      }
      : grouped
    let total = grouped.reduce(Decimal.zero) { $0 + $1.value }
    let featured = grouped.prefix(AllocationStyle.holdingColors.count)
    let other = grouped.dropFirst(featured.count).reduce(Decimal.zero) { $0 + $1.value }
    let slices = featured.enumerated().map { index, row in
      AllocationRingChart.Slice(
        id: row.id, title: row.name, amount: row.value, color: AllocationStyle.holdingColors[index])
    }
    let colors = Dictionary(uniqueKeysWithValues: slices.map { ($0.id, $0.color) })
    return Group {
      DataWarnings(
        title: L10n.text("Valuation Notes"), messages: valuationWarnings(model.overview))
      Panel {
        VStack(alignment: .leading, spacing: 16) {
          PanelTitle(
            title: L10n.text("Market Value Distribution"),
            subtitle: L10n.text(
              "Visible holdings with positive market value in their quote currency")
          ) {
            if currencies.count > 1 {
              Picker(
                L10n.text("Quote currency"),
                selection: Binding(get: { selected }, set: { currency = $0 })
              ) {
                ForEach(currencies, id: \.self) { Text($0).tag($0) }
              }.frame(width: 145).tint(AllocationStyle.accent)
            }
          }
          if grouped.isEmpty {
            FinancialContent(minHeight: 210) {
              EmptyPanel(
                L10n.text("No Valued Holdings"),
                L10n.text(
                  "This allocation requires securities with a positive market value."
                ),
                symbol: "chart.pie")
            }
          } else {
            let chart = marketChart(slices, other: other, total: total, currency: selected)
            let table = marketTable(rows, total: total, currency: selected, colors: colors)
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .top, spacing: 18) {
                chart.frame(width: 244).padding(.top, 28)
                Rectangle()
                  .fill(WorkbenchStyle.panelBorder)
                  .frame(width: 1)
                  .frame(maxHeight: .infinity)
                  .accessibilityHidden(true)
                table.frame(minWidth: 535)
              }
              .fixedSize(horizontal: false, vertical: true)
              VStack(spacing: 16) {
                chart.frame(maxWidth: 244)
                table
              }
            }
          }
        }.padding(WorkbenchStyle.panelInset)
      }
    }
  }

  private func marketChart(
    _ slices: [AllocationRingChart.Slice], other: Decimal, total: Decimal, currency: String
  ) -> some View {
    let otherLabel = L10n.text("Other Holdings")
    let remainder = AllocationRingChart.Slice(
      id: "", title: otherLabel, amount: other, color: AllocationStyle.other)
    return FinancialContent(minHeight: 224) {
      VStack(spacing: 10) {
        AllocationRingChart(
          slices: other > 0 ? slices + [remainder] : slices,
          currency: currency, title: L10n.text("Donut chart of market value allocation"),
          totalLabel: L10n.text("Total Market Value"), height: 224, emphasizesTotal: true
        )
        if other > 0 {
          HStack(spacing: 8) {
            holdingDot(AllocationStyle.other)
            Text(otherLabel)
            Text(WorkbenchFormat.percent(fraction(other, of: total) * 100))
              .monospacedDigit()
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .accessibilityElement(children: .combine)
        }
      }
    }
  }

  private func marketTable(
    _ rows: [Share], total: Decimal, currency: String, colors: [String: Color]
  ) -> some View {
    let largest = rows.map(\.value).max() ?? total
    let sorting = hidesFinancialValues ? $privateMarketOrder : $marketOrder
    let sorted = sortedTableRows(
      rows, using: sorting.wrappedValue, hidingFinancialValues: hidesFinancialValues)
    return Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 0) {
      GridRow {
        TableSortHeader(
          title: L10n.text("Security"), comparator: .text("name", { $0.name }), order: sorting)
        TableSortHeader(
          title: L10n.text("Market Value"),
          comparator: .decimal("value", { NSDecimalNumber(decimal: $0.value).stringValue }),
          order: sorting
        )
        .gridColumnAlignment(.trailing)
        TableSortHeader(
          title: L10n.text("Share"),
          comparator: .decimal("share", { NSDecimalNumber(decimal: $0.value).stringValue }),
          order: sorting
        )
        .gridColumnAlignment(.trailing)
        if !hidesFinancialValues {
          Color.clear.frame(width: 76, height: 0).accessibilityHidden(true)
        }
      }
      .font(.subheadline.weight(.medium))
      .foregroundStyle(.secondary)
      .accessibilityAddTraits(.isHeader)
      .padding(.vertical, 8)
      ForEach(sorted) { row in
        let color = colors[row.id] ?? AllocationStyle.other
        Divider().gridCellUnsizedAxes(.horizontal)
        GridRow {
          Button {
            onSecurity(row.id)
          } label: {
            HStack(spacing: 8) {
              if !hidesFinancialValues { holdingDot(color) }
              Text(row.name)
                .fontWeight(.medium)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .buttonStyle(.plain)
          .help(row.name)
          FinancialValue(
            row.value.formatted(.currency(code: currency).locale(WorkbenchFormat.locale))
          )
          .monospacedDigit().lineLimit(1)
          FinancialValue(WorkbenchFormat.percent(fraction(row.value, of: total) * 100))
            .monospacedDigit().lineLimit(1)
          if !hidesFinancialValues {
            Capsule().fill(.quaternary)
              .frame(width: 76, height: 6)
              .overlay(alignment: .leading) {
                Capsule().fill(color).frame(width: 76 * fraction(row.value, of: largest))
              }
              .accessibilityHidden(true)
          }
        }
        .padding(.vertical, 8)
      }
    }
    .font(.subheadline)
  }

  private func holdingDot(_ color: Color) -> some View {
    Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
  }

  private func fraction(_ amount: Decimal, of total: Decimal) -> Double {
    NSDecimalNumber(decimal: amount / total).doubleValue
  }

  private var taxonomyPanel: some View {
    let taxonomies = model.document.taxonomies
    let selected = taxonomies.first(where: { $0.id == taxonomyId }) ?? taxonomies.first
    let hiddenAssets = visibility.hiddenSecurityIDs(in: model.document)
      .union(visibility.hiddenPortfolioIDs(in: model.document))
    return Group {
      if let selected {
        if completed == AnalysisKey(model, selection: selected.id), let allocation {
          TaxonomySummary(allocation: allocation)
          ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: WorkbenchStyle.pageSpacing) {
              TaxonomyDistributionPanel(allocation: allocation, taxonomy: selected).frame(
                minWidth: 480)
              classificationPanel(taxonomies, selected: selected, hiddenAssets: hiddenAssets)
                .frame(minWidth: 430)
            }
            VStack(spacing: WorkbenchStyle.pageSpacing) {
              TaxonomyDistributionPanel(allocation: allocation, taxonomy: selected)
              classificationPanel(taxonomies, selected: selected, hiddenAssets: hiddenAssets)
            }
          }
        } else {
          classificationPanel(taxonomies, selected: selected, hiddenAssets: hiddenAssets)
        }
        allocationPanel(taxonomyId: selected.id)
        if model.reportScopeSelection == .client {
          RebalancingPanel(model: model, taxonomy: selected, onSecurity: onSecurity).id(selected.id)
        } else {
          Label(
            L10n.text("Select the entire portfolio to rebalance it."),
            systemImage: "info.circle"
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      } else {
        classificationPanel(taxonomies, selected: nil, hiddenAssets: hiddenAssets)
      }
    }.task(id: AnalysisKey(model, selection: selected?.id ?? "")) {
      guard let selected else {
        allocation = nil
        return
      }
      let key = AnalysisKey(model, selection: selected.id)
      var options = model.options
      options.from = options.date
      let request = ReportAnalysisRequest(model, options: options)
      allocationError = nil
      do {
        let id = selected.id
        let result = try await calculateReport {
          let context = try request.prepare()
          return try calculateTaxonomyAllocation(
            context.document, taxonomyId: id, options: context.options)
        }
        guard !Task.isCancelled else { return }
        allocation = result
      } catch {
        if !Task.isCancelled {
          allocation = nil
          allocationError = error.localizedDescription
        }
      }
      if !Task.isCancelled { completed = key }
    }.sheet(item: $editor) { item in
      TaxonomySheet(row: item.row, model: model) { taxonomyId = $0 }
    }
  }

  private func classificationPanel(
    _ taxonomies: [Taxonomy], selected: Taxonomy?, hiddenAssets: Set<String>
  ) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Classifications"),
          subtitle: L10n.text("Categories, target weights and assignments")
        ) {
          Button {
            editor = EditableItem(row: nil)
          } label: {
            Label(L10n.text("Add"), systemImage: "plus")
          }.buttonStyle(.borderedProminent).tint(WorkbenchStyle.teal)
        }
        if let selected {
          HStack {
            Picker(
              L10n.text("Classification"),
              selection: Binding(get: { selected.id }, set: { taxonomyId = $0 })
            ) {
              ForEach(taxonomies) { Text($0.name).tag($0.id) }
            }.frame(maxWidth: 330)
            Button {
              editor = EditableItem(row: selected)
            } label: {
              Label(L10n.text("Edit"), systemImage: "pencil")
            }
          }
          CategoryBranch(
            category: selected.root, names: ledgerNames(model.document),
            hiddenAssets: hiddenAssets, root: true)
        } else {
          EmptyPanel(
            L10n.text("No Classifications"),
            L10n.text(
              "Create a classification or import existing categories from Portfolio Performance."
            )
          )
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func allocationPanel(taxonomyId: String) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          L10n.text("Actual and Target Allocation"),
          L10n.text("Weights and deviations at a glance.")
        )
        .padding([.top, .horizontal], 14)
        if completed != AnalysisKey(model, selection: taxonomyId) {
          ProgressView().frame(maxWidth: .infinity, minHeight: 110)
        } else if let allocation {
          TaxonomyComparison(allocation: allocation)
            .padding(.horizontal, WorkbenchStyle.panelInset)
          DisclosureGroup(L10n.text("Detailed Values")) {
            SortableTable(allocation.items) { sort in
              TableColumn(L10n.text("Category"), sortUsing: sort.text("category", { $0.name })) {
                row in
                Text(row.name).lineLimit(1).padding(.leading, CGFloat(min(row.depth, 7) * 9))
              }.width(min: 130)
              TableColumn(
                L10n.text("Actual Value"), sortUsing: sort.decimal("actual", { $0.actualValue })
              ) { row in
                FinancialValue(
                  WorkbenchFormat.money(row.actualValue, allocation.currency)
                ).monospacedDigit()
              }.width(min: 74)
              TableColumn(
                L10n.text("Actual Weight"),
                sortUsing: sort.number("weight", financial: true, { $0.actualPercent })
              ) { row in
                FinancialValue(WorkbenchFormat.percent(row.actualPercent)).monospacedDigit()
              }.width(min: 65)
              TableColumn(
                L10n.text("Target Value"), sortUsing: sort.decimal("target", { $0.targetValue })
              ) { row in
                FinancialValue(
                  WorkbenchFormat.money(row.targetValue, allocation.currency)
                ).monospacedDigit()
              }.width(min: 75)
              TableColumn(
                L10n.text("Target Weight"),
                sortUsing: sort.number("targetWeight", financial: true, { $0.targetPercent })
              ) { row in
                FinancialValue(WorkbenchFormat.percent(row.targetPercent)).monospacedDigit()
              }.width(min: 65)
              TableColumn(
                L10n.text("Deviation"), sortUsing: sort.decimal("deviation", { $0.difference })
              ) { row in
                FinancialValue(
                  WorkbenchFormat.money(row.difference, allocation.currency)
                ).monospacedDigit()
              }.width(min: 87)
              TableColumn(
                L10n.text("Adjustment to Target"),
                sortUsing: sort.decimal(
                  "adjustment",
                  {
                    WorkbenchFormat.decimal($0.difference).map {
                      NSDecimalNumber(decimal: -$0).stringValue
                    }
                  })
              ) { row in
                if hidesFinancialValues {
                  FinancialValue("")
                } else if let difference = WorkbenchFormat.decimal(row.difference), difference != 0
                {
                  let amount = WorkbenchFormat.money(
                    NSDecimalNumber(decimal: abs(difference)).stringValue, allocation.currency)
                  Text(
                    difference < 0
                      ? L10n.text("Add: %@", amount)
                      : L10n.text("Reduce: %@", amount)
                  )
                  .monospacedDigit()
                } else {
                  Text(row.difference == nil ? "—" : L10n.text("No Adjustment")).foregroundStyle(
                    .secondary)
                }
              }.width(min: 124)
            }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
              height: tableHeight(allocation.items.count))
          }.padding(.horizontal, WorkbenchStyle.panelInset)
          DataWarnings(
            title: L10n.text("Classification Notes"), messages: allocation.warnings
          )
          .padding(.horizontal, 14)
        } else if let allocationError {
          DataWarnings(
            title: L10n.text("Could Not Calculate Allocation"),
            messages: [allocationError]
          ).padding(.horizontal, 14)
        }
      }.padding(.bottom, 9)
    }
  }

  package init(model: FeatureModel, onSecurity: @escaping (String) -> Void) {
    self.model = model
    self.onSecurity = onSecurity
  }
}

package struct CategoryBranch: View {
  package let category: Classification
  package let names: [String: String]
  package let hiddenAssets: Set<String>
  @State private var expanded: Bool

  package init(
    category: Classification, names: [String: String], hiddenAssets: Set<String>,
    root: Bool = false
  ) {
    self.category = category
    self.names = names
    self.hiddenAssets = hiddenAssets
    _expanded = State(initialValue: root)
  }

  package var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: 6) {
        ForEach(category.children) {
          CategoryBranch(category: $0, names: names, hiddenAssets: hiddenAssets)
        }
        let assignments = category.assignments.enumerated().filter {
          !hiddenAssets.contains($0.element.vehicleId)
        }
        ForEach(assignments, id: \.offset) { _, item in
          HStack {
            Text(names[item.vehicleId] ?? L10n.text("Unknown Asset")).foregroundStyle(
              .secondary)
            Spacer()
            FinancialValue(weightLabel(item.weight)).monospacedDigit()
          }.font(.caption)
        }
      }.padding(.top, 5).padding(.leading, 6)
    } label: {
      HStack {
        Label(category.name, systemImage: "folder")
        Spacer()
        if let weight = category.weight {
          FinancialValue(weightLabel(weight))
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
      }.font(.subheadline)
    }
  }
}

package func weightLabel(_ weight: String) -> String {
  WorkbenchFormat.percent(
    WorkbenchFormat.decimal(weight).map { NSDecimalNumber(decimal: $0 / 100).doubleValue })
}
