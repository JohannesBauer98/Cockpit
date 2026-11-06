import Foundation
import PortfolioCore
import SwiftUI

struct EditableItem<Row>: Identifiable {
  let id = UUID()
  let row: Row?
}

struct AllocationPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let onSecurity: (String) -> Void
  @State private var mode = "market"
  @State private var currency = ""
  @State private var taxonomyId = ""
  @State private var editor: EditableItem<Taxonomy>?
  @State private var allocation: TaxonomyAllocation?
  @State private var completed: AnalysisKey?
  @State private var allocationError: String?

  private struct Share: Identifiable {
    let id: String
    let name: String
    var value: Decimal
  }

  var body: some View {
    PageTitle(
      title: L10n.text("Allokation"),
      subtitle: L10n.text("Marktwertanteile und Klassifizierungen deiner Anlagen.")
    ) { ReportScopePicker(model: model) }
    Picker(L10n.text("Ansicht"), selection: $mode) {
      Text(L10n.text("Marktwerte")).tag("market")
      Text(L10n.text("Klassifizierungen")).tag("taxonomy")
    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 255)
    if mode == "market" { marketPanel } else { taxonomyPanel }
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
    let other = grouped.dropFirst(7).reduce(Decimal.zero) { $0 + $1.value }
    let chart =
      Array(grouped.prefix(7))
      + (other > 0 ? [Share(id: "", name: L10n.text("Weitere Positionen"), value: other)] : [])
    return Group {
      DataWarnings(
        title: L10n.text("Bewertungshinweise"), messages: valuationWarnings(model.overview))
      Panel {
        VStack(alignment: .leading, spacing: 10) {
          PanelTitle(
            title: L10n.text("Verteilung der Wertpapiere"),
            subtitle: L10n.text("Sichtbare Bestände mit positivem Marktwert in ihrer Kurswährung")
          ) {
            if currencies.count > 1 {
              Picker(
                L10n.text("Kurswährung"),
                selection: Binding(get: { selected }, set: { currency = $0 })
              ) {
                ForEach(currencies, id: \.self) { Text($0).tag($0) }
              }.frame(width: 145)
            }
          }
          FinancialContent(minHeight: 210) {
            if chart.isEmpty {
              EmptyPanel(
                L10n.text("Keine bewerteten Positionen"),
                L10n.text(
                  "Für diese Verteilung werden Wertpapierbestände mit positivem Marktwert benötigt."
                ),
                symbol: "chart.pie")
            } else {
              ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 20) {
                  donut(chart, currency: selected)
                  legend(chart, total: total)
                }
                VStack(alignment: .leading, spacing: 12) {
                  donut(chart, currency: selected)
                  legend(chart, total: total)
                }
              }
            }
          }
        }.padding(14)
      }
      if !grouped.isEmpty {
        Panel {
          VStack(alignment: .leading, spacing: 8) {
            PanelTitle(
              L10n.text("Marktwertanteile"),
              L10n.text("Bewertete Positionen in %@", selected)
            ).padding(
              [.top, .horizontal], 14)
            Table(rows) {
              TableColumn(L10n.text("Wertpapier")) { row in
                Button(row.name) { onSecurity(row.id) }.buttonStyle(.link)
              }.width(min: 145)
              TableColumn(L10n.text("Marktwert")) { row in
                FinancialValue(
                  WorkbenchFormat.money(NSDecimalNumber(decimal: row.value).stringValue, selected)
                ).monospacedDigit()
              }.width(min: 86)
              TableColumn(L10n.text("Anteil")) { row in
                FinancialValue(
                  WorkbenchFormat.percent(
                    NSDecimalNumber(decimal: row.value / total * 100).doubleValue)
                ).monospacedDigit()
              }.width(min: 70)
            }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
              height: tableHeight(grouped.count))
          }
        }
      }
    }
  }

  private func donut(_ items: [Share], currency: String) -> some View {
    AllocationRingChart(
      slices: items.enumerated().map { index, row in
        AllocationRingChart.Slice(
          id: row.id, title: row.name, amount: row.value,
          color: WorkbenchChartStyle.seriesColor(at: index))
      },
      currency: currency, title: L10n.text("Ringdiagramm der Marktwertanteile"),
      totalLabel: L10n.text("Marktwert"),
      height: 210
    )
    .frame(width: 220)
  }

  private func legend(_ items: [Share], total: Decimal) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(Array(items.enumerated()), id: \.element.id) { index, row in
        HStack {
          Circle().fill(WorkbenchChartStyle.seriesColor(at: index)).frame(width: 7, height: 7)
            .accessibilityHidden(true)
          if row.id.isEmpty {
            Text(row.name)
          } else {
            Button(row.name) { onSecurity(row.id) }.buttonStyle(.link).lineLimit(1)
          }
          Spacer(minLength: 10)
          Text(
            WorkbenchFormat.percent(NSDecimalNumber(decimal: row.value / total * 100).doubleValue)
          ).monospacedDigit()
        }
      }
    }.font(.subheadline).frame(minWidth: 180, maxWidth: .infinity)
  }

  private var taxonomyPanel: some View {
    let taxonomies = model.document.taxonomies
    let selected = taxonomies.first(where: { $0.id == taxonomyId }) ?? taxonomies.first
    let hiddenAssets = visibility.hiddenSecurityIDs(in: model.document)
      .union(visibility.hiddenPortfolioIDs(in: model.document))
    return Group {
      Panel {
        VStack(alignment: .leading, spacing: 10) {
          PanelTitle(
            title: L10n.text("Klassifizierungen"),
            subtitle: L10n.text("Kategorien, Zielgewichtungen und Zuordnungen")
          ) {
            Button {
              editor = EditableItem(row: nil)
            } label: {
              Label(L10n.text("Hinzufügen"), systemImage: "plus")
            }.buttonStyle(.borderedProminent)
          }
          if let selected {
            HStack {
              Picker(
                L10n.text("Klassifizierung"),
                selection: Binding(get: { selected.id }, set: { taxonomyId = $0 })
              ) {
                ForEach(taxonomies) { Text($0.name).tag($0.id) }
              }.frame(maxWidth: 330)
              Button {
                editor = EditableItem(row: selected)
              } label: {
                Label(L10n.text("Bearbeiten"), systemImage: "pencil")
              }
            }
            CategoryBranch(
              category: selected.root, names: ledgerNames(model.document),
              hiddenAssets: hiddenAssets, root: true)
          } else {
            EmptyPanel(
              L10n.text("Keine Klassifizierungen"),
              L10n.text(
                "Lege eine Klassifizierung an oder importiere bestehende Kategorien aus Portfolio Performance."
              )
            )
          }
        }.padding(14)
      }.sheet(item: $editor) { item in
        TaxonomySheet(row: item.row, model: model) { taxonomyId = $0 }
      }
      if let selected {
        allocationPanel(taxonomyId: selected.id)
        if model.reportScopeSelection == .client {
          RebalancingPanel(model: model, taxonomy: selected, onSecurity: onSecurity).id(selected.id)
        } else {
          Label(
            L10n.text("Wähle für die Umschichtung das gesamte Portfolio."),
            systemImage: "info.circle"
          )
          .font(.caption).foregroundStyle(.secondary)
        }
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
        allocation = try await calculateReport {
          let context = try request.prepare()
          return try calculateTaxonomyAllocation(
            context.document, taxonomyId: id, options: context.options)
        }
      } catch {
        if !Task.isCancelled {
          allocation = nil
          allocationError = error.localizedDescription
        }
      }
      if !Task.isCancelled { completed = key }
    }
  }

  private func allocationPanel(taxonomyId: String) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          L10n.text("Ist- und Zielallokation"),
          L10n.text("Abweichung zeigt den Istwert abzüglich des Zielwerts.")
        )
        .padding([.top, .horizontal], 14)
        if completed != AnalysisKey(model, selection: taxonomyId) {
          ProgressView().frame(maxWidth: .infinity, minHeight: 110)
        } else if let allocation {
          Table(allocation.items) {
            TableColumn(L10n.text("Kategorie")) { row in
              Text(row.name).lineLimit(1).padding(.leading, CGFloat(min(row.depth, 7) * 9))
            }.width(min: 130)
            TableColumn(L10n.text("Istwert")) { row in
              FinancialValue(
                WorkbenchFormat.money(row.actualValue, allocation.currency)
              ).monospacedDigit()
            }.width(min: 74)
            TableColumn(L10n.text("Istanteil")) { row in
              FinancialValue(WorkbenchFormat.percent(row.actualPercent)).monospacedDigit()
            }.width(min: 65)
            TableColumn(L10n.text("Zielwert")) { row in
              FinancialValue(
                WorkbenchFormat.money(row.targetValue, allocation.currency)
              ).monospacedDigit()
            }.width(min: 75)
            TableColumn(L10n.text("Zielanteil")) { row in
              FinancialValue(WorkbenchFormat.percent(row.targetPercent)).monospacedDigit()
            }.width(min: 65)
            TableColumn(L10n.text("Abweichung")) { row in
              FinancialValue(
                WorkbenchFormat.money(row.difference, allocation.currency)
              ).monospacedDigit()
            }.width(min: 87)
            TableColumn(L10n.text("Ausgleich zum Ziel")) { row in
              if hidesFinancialValues {
                FinancialValue("")
              } else if let difference = WorkbenchFormat.decimal(row.difference), difference != 0 {
                let amount = WorkbenchFormat.money(
                  NSDecimalNumber(decimal: abs(difference)).stringValue, allocation.currency)
                Text(
                  difference < 0
                    ? L10n.text("Zuführen: %@", amount)
                    : L10n.text("Reduzieren: %@", amount)
                )
                .monospacedDigit()
              } else {
                Text(row.difference == nil ? "—" : L10n.text("Kein Ausgleich")).foregroundStyle(
                  .secondary)
              }
            }.width(min: 124)
          }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
            height: tableHeight(allocation.items.count))
          DataWarnings(
            title: L10n.text("Hinweise zur Klassifizierung"), messages: allocation.warnings
          )
          .padding(.horizontal, 14)
        } else if let allocationError {
          DataWarnings(
            title: L10n.text("Allokation konnte nicht berechnet werden"),
            messages: [allocationError]
          ).padding(.horizontal, 14)
        }
      }.padding(.bottom, 9)
    }
  }
}

private struct CategoryBranch: View {
  let category: Classification
  let names: [String: String]
  let hiddenAssets: Set<String>
  @State private var expanded: Bool

  init(
    category: Classification, names: [String: String], hiddenAssets: Set<String>,
    root: Bool = false
  ) {
    self.category = category
    self.names = names
    self.hiddenAssets = hiddenAssets
    _expanded = State(initialValue: root)
  }

  var body: some View {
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
            Text(names[item.vehicleId] ?? L10n.text("Unbekannte Anlage")).foregroundStyle(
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

private func weightLabel(_ weight: String) -> String {
  WorkbenchFormat.percent(
    WorkbenchFormat.decimal(weight).map { NSDecimalNumber(decimal: $0 / 100).doubleValue })
}

private struct TaxonomySheet: View {
  let row: Taxonomy?
  @ObservedObject var model: AppModel
  let onSave: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var root: Classification
  @State private var selection: String
  @State private var vehicle = ""
  @State private var error: String?
  @State private var deleting = false

  init(row: Taxonomy?, model: AppModel, onSave: @escaping (String) -> Void) {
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

  var body: some View {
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
        ? L10n.text("Klassifizierung hinzufügen") : L10n.text("Klassifizierung bearbeiten"),
      subtitle: nil, error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() },
      submit: save
    ) {
      TextField("Name", text: $name)
      Picker(L10n.text("Kategorie"), selection: $selection) {
        ForEach(nodes(root), id: \.0.id) { node, depth in
          Text(String(repeating: "· ", count: depth) + node.name).tag(node.id)
        }
      }
      TextField(L10n.text("Kategoriename"), text: field(\.name))
      TextField(L10n.text("Zielgewicht in %"), text: percentField())
      Button {
        addCategory()
      } label: {
        Label(L10n.text("Untergruppe hinzufügen"), systemImage: "plus")
      }
      if selection != root.id {
        Button(L10n.text("Untergruppe entfernen"), role: .destructive) {
          removeCategory(selection, from: &root)
          selection = root.id
        }
      }
      Section(L10n.text("Zuordnungen")) {
        ForEach(assignments, id: \.offset) { index, item in
          HStack {
            Text(names[item.vehicleId] ?? L10n.text("Unbekannte Anlage"))
            Spacer()
            TextField(L10n.text("Anteil in %"), text: percentField(assignment: index)).frame(
              width: 60)
            Button(role: .destructive) {
              drafts.removeValue(forKey: draftKey(category: selected.id, vehicle: item.vehicleId))
              update { $0.assignments.remove(at: index) }
            } label: {
              Image(systemName: "trash")
            }.buttonStyle(.borderless).accessibilityLabel(L10n.text("Zuordnung entfernen"))
          }
        }
        let canAssign = options.contains { $0.id == vehicle }
        Picker(
          L10n.text("Wertpapier oder Konto"),
          selection: Binding(get: { canAssign ? vehicle : "" }, set: { vehicle = $0 })
        ) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(options, id: \.id) { Text($0.name).tag($0.id) }
        }
        Button(L10n.text("Zuordnen"), action: addAssignment).disabled(!canAssign)
      }
      if row != nil {
        Button(L10n.text("Klassifizierung löschen …"), role: .destructive) { deleting = true }
      }
    }
    .onChange(of: selection) { _, _ in vehicle = "" }
    .confirmationDialog(L10n.text("Klassifizierung löschen?"), isPresented: $deleting) {
      Button(L10n.text("Löschen"), role: .destructive) { remove() }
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
          "Gewichte müssen zwischen 0 und 100 % liegen und dürfen höchstens zwei Nachkommastellen haben."
        )
      )
    }
    return NSDecimalNumber(decimal: decimal * 100).stringValue
  }

  private func normalized(_ node: Classification) throws -> Classification {
    var node = node
    node.name = try WorkbenchFormat.validatedName(node.name, label: L10n.text("Kategoriename"))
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
            L10n.text("Eine Anlage darf insgesamt höchstens zu 100 % zugeordnet werden."))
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
