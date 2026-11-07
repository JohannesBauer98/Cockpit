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

package struct TaxonomySheet: View {
  package let row: Taxonomy?
  @ObservedObject package var model: FeatureModel
  package let onSave: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var root: Classification
  @State private var selection: String
  @State private var vehicle = ""
  @State private var error: String?
  @State private var deleting = false

  package init(row: Taxonomy?, model: FeatureModel, onSave: @escaping (String) -> Void) {
    self.row = row
    self.model = model
    self.onSave = onSave
    let root = row?.root ?? Classification(id: UUID().uuidString, name: "Gesamt", weight: "10000")
    _name = State(initialValue: row?.name ?? "")
    _root = State(initialValue: root)
    _selection = State(initialValue: root.id)
  }

  private func nodes(_ node: Classification, depth: Int = 0) -> [(Classification, Int)] {
    [(node, depth)] + node.children.flatMap { nodes($0, depth: depth + 1) }
  }
  private var selected: Classification { nodes(root).first { $0.0.id == selection }?.0 ?? root }

  package var body: some View {
    let document = model.document
    let names = ledgerNames(document)
    let visibleSecurities = visibility.securities(in: document)
    let hiddenAssets = visibility.hiddenSecurityIDs(in: document)
      .union(visibility.hiddenPortfolioIDs(in: document))
    let options =
      (visibleSecurities.map {
        (id: $0.id, name: assetStatusLabel(names[$0.id] ?? $0.name, retired: $0.retired))
      } + document.accounts.map { (id: $0.id, name: names[$0.id] ?? $0.name) })
      .filter { option in !selected.assignments.contains { $0.vehicleId == option.id } }
      .sorted { $0.name < $1.name }
    let assignments = selected.assignments.enumerated().filter {
      !hiddenAssets.contains($0.element.vehicleId)
    }
    SheetLayout(
      title: row == nil
        ? L10n.text("Add Classification") : L10n.text("Edit Classification"),
      subtitle: nil, error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() },
      submit: save
    ) {
      TextField("Name", text: $name)
      Picker(L10n.text("Category"), selection: $selection) {
        ForEach(nodes(root), id: \.0.id) { node, depth in
          Text(String(repeating: "· ", count: depth) + node.name).tag(node.id)
        }
      }
      TextField(L10n.text("Category Name"), text: field(\.name))
      TextField(L10n.text("Target Weight in %"), text: percentField())
      Button {
        addCategory()
      } label: {
        Label(L10n.text("Add Subgroup"), systemImage: "plus")
      }
      if selection != root.id {
        Button(L10n.text("Remove Subgroup"), role: .destructive) {
          removeCategory(selection, from: &root)
          selection = root.id
        }
      }
      Section(L10n.text("Assignments")) {
        ForEach(assignments, id: \.offset) { index, item in
          HStack {
            Text(names[item.vehicleId] ?? L10n.text("Unknown Asset"))
            Spacer()
            TextField(L10n.text("Share in %"), text: percentField(assignment: index)).frame(
              width: 60)
            Button(role: .destructive) {
              drafts.removeValue(forKey: draftKey(category: selected.id, vehicle: item.vehicleId))
              update { $0.assignments.remove(at: index) }
            } label: {
              Image(systemName: "trash")
            }.buttonStyle(.borderless).accessibilityLabel(L10n.text("Remove Assignment"))
          }
        }
        let canAssign = options.contains { $0.id == vehicle }
        Picker(
          L10n.text("Security or Account"),
          selection: Binding(get: { canAssign ? vehicle : "" }, set: { vehicle = $0 })
        ) {
          Text(L10n.text("Please select")).tag("")
          ForEach(options, id: \.id) { Text($0.name).tag($0.id) }
        }
        Button(L10n.text("Assign"), action: addAssignment).disabled(!canAssign)
      }
      if row != nil {
        Button(L10n.text("Delete Classification …"), role: .destructive) { deleting = true }
      }
    }
    .onChange(of: selection) { _, _ in vehicle = "" }
    .confirmationDialog(L10n.text("Delete Classification?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive) { remove() }
    }
  }

  private func update(_ action: (inout Classification) -> Void) {
    func apply(_ node: inout Classification) {
      if node.id == selection {
        action(&node)
        return
      }
      for index in node.children.indices { apply(&node.children[index]) }
    }
    apply(&root)
  }

  private func field(_ path: WritableKeyPath<Classification, String>) -> Binding<String> {
    Binding(
      get: { selected[keyPath: path] }, set: { value in update { $0[keyPath: path] = value } })
  }

  @State private var drafts: [String: String] = [:]

  private func percentField(assignment: Int? = nil) -> Binding<String> {
    let row = assignment.flatMap {
      selected.assignments.indices.contains($0) ? selected.assignments[$0] : nil
    }
    let key = draftKey(category: selected.id, vehicle: row?.vehicleId)
    let raw = row?.weight ?? selected.weight ?? "10000"
    let initial =
      WorkbenchFormat.decimal(raw).map { NSDecimalNumber(decimal: $0 / 100).stringValue } ?? raw
    return Binding(get: { drafts[key] ?? initial }, set: { drafts[key] = $0 })
  }

  private func draftKey(category: String, vehicle: String?) -> String {
    vehicle.map { "\(category)/\($0)" } ?? category
  }

  private func resolvedWeight(_ old: String?, category: String, vehicle: String? = nil) throws
    -> String?
  {
    guard let input = drafts[draftKey(category: category, vehicle: vehicle)] else { return old }
    let value = WorkbenchFormat.trimmed(input).replacingOccurrences(of: ",", with: ".")
    guard value.range(of: #"^\d{1,3}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
      let decimal = WorkbenchFormat.decimal(value), decimal <= 100
    else {
      throw ViewInputError(
        L10n.text(
          "Weights must be between 0 and 100% and have at most two decimal places."
        )
      )
    }
    return NSDecimalNumber(decimal: decimal * 100).stringValue
  }

  private func normalized(_ node: Classification) throws -> Classification {
    var node = node
    node.name = try WorkbenchFormat.validatedName(node.name, label: L10n.text("Category Name"))
    node.weight = try resolvedWeight(node.weight, category: node.id)
    node.assignments = try node.assignments.map { assignment in
      var assignment = assignment
      assignment.weight =
        try resolvedWeight(assignment.weight, category: node.id, vehicle: assignment.vehicleId)
        ?? assignment.weight
      return assignment
    }
    node.children = try node.children.map(normalized)
    return node
  }

  private func addCategory() {
    let child = Classification(id: UUID().uuidString, name: "Neue Untergruppe", weight: "0")
    update { $0.children.append(child) }
    selection = child.id
  }

  private func addAssignment() {
    guard !vehicle.isEmpty else { return }
    let taken = nodes((try? normalized(root)) ?? root).flatMap { $0.0.assignments }.filter {
      $0.vehicleId == vehicle
    }.reduce(Decimal.zero) { $0 + (WorkbenchFormat.decimal($1.weight) ?? 0) }
    let remaining = NSDecimalNumber(decimal: max(0, 10000 - taken)).stringValue
    let id = vehicle
    update { $0.assignments.append(ClassificationAssignment(vehicleId: id, weight: remaining)) }
    vehicle = ""
  }

  private func removeCategory(_ id: String, from node: inout Classification) {
    node.children.removeAll { $0.id == id }
    for index in node.children.indices { removeCategory(id, from: &node.children[index]) }
  }

  private func save() {
    let id = row?.id ?? UUID().uuidString
    if model.updateDocument(
      "Klassifizierung gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let root = try normalized(root)
        var totals: [String: Decimal] = [:]
        for (node, _) in nodes(root) {
          for item in node.assignments {
            totals[item.vehicleId, default: 0] += WorkbenchFormat.decimal(item.weight) ?? 0
          }
        }
        guard totals.values.allSatisfy({ $0 <= 10000 }) else {
          throw ViewInputError(
            L10n.text("Total assignments for an asset cannot exceed 100%."))
        }
        upsert(Taxonomy(id: id, name: name, root: root), in: &document.taxonomies)
      })
    {
      onSave(id)
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument(
      "Klassifizierung gelöscht", { $0.taxonomies.removeAll { $0.id == row.id } })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
