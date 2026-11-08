import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct TaxonomySheet: View {
  package let row: Taxonomy?
  @ObservedObject package var model: FeatureModel
  package let onSave: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @FocusState private var focusedField: Field?
  private enum Field: Hashable { case name, category, weight, assignment(String) }
  @State private var name: String
  @State private var root: Classification
  @State private var selection: String
  @State private var pickerPresented = false
  @State private var pickerSession = UUID()
  @State private var assignmentVisibility: AssetVisibility
  @State private var error: String?
  @State private var deleting = false

  package init(
    row: Taxonomy?, model: FeatureModel, selectedCategory: String? = nil,
    assignmentVisibility: AssetVisibility = .active,
    onSave: @escaping (String) -> Void
  ) {
    self.row = row
    self.model = model
    self.onSave = onSave
    _assignmentVisibility = State(initialValue: assignmentVisibility)
    let root = row?.root ?? Classification(id: UUID().uuidString, name: "Gesamt", weight: "10000")
    _name = State(initialValue: row?.name ?? "")
    _root = State(initialValue: root)
    _selection = State(initialValue: selectedCategory ?? root.id)
  }

  private func nodes(_ node: Classification, depth: Int = 0) -> [(Classification, Int)] {
    [(node, depth)] + node.children.flatMap { nodes($0, depth: depth + 1) }
  }
  private var selected: Classification { nodes(root).first { $0.0.id == selection }?.0 ?? root }

  package var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      Divider()
      if hidesFinancialValues {
        FinancialPrivacyNotice(minHeight: 480)
      } else {
        VStack(alignment: .leading, spacing: 22) {
          labeledField(L10n.text("Classification Name")) {
            TextField(L10n.text("Classification Name"), text: $name)
              .focused($focusedField, equals: .name)
              .accessibilityIdentifier("classification.name")
          }
          HStack(alignment: .top, spacing: 22) {
            categoryTree.frame(width: 270)
            ScrollView {
              VStack(alignment: .leading, spacing: 16) {
                categoryFields
                assignmentFields
              }
              .padding(2)
            }
          }
          .frame(height: 540)
        }
        .padding(24)
      }
      if !hidesFinancialValues, let error {
        Label(error, systemImage: "exclamationmark.circle")
          .font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 24).padding(.bottom, 16)
      }
      Divider()
      footer
    }
    .frame(width: 940)
    .background(WorkbenchStyle.panel)
    .tint(WorkbenchStyle.teal)
    .onAppear { if !hidesFinancialValues { focusedField = .name } }
    .onChange(of: selection) { _, _ in pickerPresented = false }
    .onChange(of: hidesFinancialValues) { _, hidden in
      if hidden { pickerPresented = false }
    }
    .confirmationDialog(L10n.text("Delete Classification?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive) { remove() }
    }
  }

  private var header: some View {
    HStack(spacing: 14) {
      Image(systemName: "list.bullet.indent")
        .font(.system(size: 24, weight: .medium))
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 52, height: 52)
        .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(row == nil ? L10n.text("Add Classification") : L10n.text("Edit Classification"))
          .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        if !hidesFinancialValues {
          Text(L10n.text("Create categories and assign securities or accounts."))
            .font(.subheadline).foregroundStyle(.secondary)
        }
      }
    }
    .padding(24)
  }

  private var categoryTree: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L10n.text("Categories")).font(.headline).padding(.horizontal, 12)
      List(selection: $selection) {
        ForEach(nodes(root), id: \.0.id) { node, depth in
          HStack(spacing: 8) {
            Image(systemName: depth == 0 ? "list.bullet.indent" : "circle.fill")
              .font(.system(size: depth == 0 ? 14 : 8))
              .foregroundStyle(WorkbenchStyle.teal)
              .accessibilityHidden(true)
            Text(node.name).lineLimit(1).help(node.name)
              .fontWeight(node.id == selection ? .semibold : .regular)
          }
          .padding(.leading, CGFloat(depth) * 12)
          .padding(.vertical, 4)
          .tag(node.id)
          .accessibilityIdentifier("classification.category.\(node.id)")
        }
      }
      .listStyle(.sidebar).scrollContentBackground(.hidden)
      .accessibilityLabel(L10n.text("Categories"))
      Divider().padding(.horizontal, 12)
      VStack(spacing: 8) {
        Image(systemName: "folder.badge.plus")
          .font(.title2).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
        Button(action: addCategory) {
          Label(L10n.text("Create Subcategory"), systemImage: "plus")
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .accessibilityIdentifier("classification.addCategory")
        Text(L10n.text("Under “%@”", selected.name))
          .font(.caption).foregroundStyle(.secondary).lineLimit(2)
          .multilineTextAlignment(.center)
      }
      .padding(12)
      .frame(maxWidth: .infinity)
      .background(WorkbenchStyle.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
      .padding(.horizontal, 12)
    }
    .padding(.vertical, 14)
    .background(WorkbenchStyle.teal.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
  }

  private var categoryFields: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(categoryPath(root, to: selected.id)?.joined(separator: " › ") ?? selected.name)
        .font(.subheadline).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      card {
        HStack {
          Text(L10n.text("Edit Category")).font(.headline)
          Spacer()
          if selection != root.id {
            Button(role: .destructive) {
              removeCategory(selection, from: &root)
              selection = root.id
            } label: {
              Image(systemName: "trash")
            }
            .buttonStyle(.borderless).accessibilityLabel(L10n.text("Remove Subgroup"))
          }
        }
        HStack(alignment: .top, spacing: 16) {
          labeledField(L10n.text("Category Name")) {
            TextField(L10n.text("Category Name"), text: field(\.name))
              .focused($focusedField, equals: .category)
              .accessibilityIdentifier("classification.categoryName")
          }
          labeledField(L10n.text("Target Weight in %")) {
            HStack {
              TextField(L10n.text("Target Weight in %"), text: percentField())
                .monospacedDigit().focused($focusedField, equals: .weight)
                .accessibilityIdentifier("classification.targetWeight")
              Text("%").foregroundStyle(.secondary).accessibilityHidden(true)
            }
          }
          .frame(width: 140)
        }
        if selection == root.id {
          Text(L10n.text("The selected category is the top level."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private func categoryPath(_ node: Classification, to id: String) -> [String]? {
    if node.id == id { return [node.name] }
    for child in node.children {
      if let path = categoryPath(child, to: id) { return [node.name] + path }
    }
    return nil
  }

  private var assignmentFields: some View {
    let list = assignmentList
    return card(spacing: 10) {
      VStack(alignment: .leading, spacing: 5) {
        Text(L10n.text("Assign Securities & Accounts")).font(.headline)
        Text(L10n.text("Assign existing entries to “%@”.", selected.name))
          .font(.caption).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 6) {
        Picker(L10n.text("Status"), selection: $assignmentVisibility) {
          Text(L10n.text("Active")).tag(AssetVisibility.active)
          Text(L10n.text("Inactive")).tag(AssetVisibility.inactive)
          Text(L10n.text("All")).tag(AssetVisibility.all)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("classification.status")
        Text(L10n.text("Filter applies to the list and selection."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if list.hiddenCount > 0 {
        HStack(spacing: 8) {
          Label(L10n.text("%@ assignments hidden by status filter.", String(list.hiddenCount)),
            systemImage: "info.circle")
            .font(.caption).foregroundStyle(.secondary)
          Spacer(minLength: 0)
          Button(L10n.text("Show all")) { assignmentVisibility = .all }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("classification.showAll")
        }
        .padding(10)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
      }
      Button {
        pickerSession = UUID()
        pickerPresented = true
      } label: {
        Label(L10n.text("Assign Security or Account"), systemImage: "plus")
      }
      .controlSize(.large)
      .accessibilityIdentifier("classification.chooseAssets")
      .popover(isPresented: $pickerPresented, arrowEdge: .top) {
        TaxonomyAssetPicker(list: assignmentList, visibility: $assignmentVisibility, categoryName: selected.name,
          assign: { ids in
            addAssignments(ids)
            pickerPresented = false
          }, cancel: { pickerPresented = false })
          .id(pickerSession)
      }
      Divider()
      HStack(alignment: .bottom, spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text(L10n.text("Already assigned")).font(.subheadline.weight(.semibold))
          Text(L10n.text("%@ entries · %@ inactive", String(list.totalCount), String(list.inactiveCount)))
            .font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        if !list.entries.isEmpty {
          Text(L10n.text("Assignment Share"))
            .font(.caption).foregroundStyle(.secondary)
            .padding(.trailing, 26)
        }
      }
      if list.entries.isEmpty {
        VStack(spacing: 8) {
          Image(systemName: "tray").font(.system(size: 28)).foregroundStyle(.tertiary)
            .accessibilityHidden(true)
          Text(list.totalCount == 0 ? L10n.text("No assignments yet")
            : L10n.text("No assignments match this status."))
            .font(.subheadline.weight(.medium))
          Text(list.totalCount == 0 ? L10n.text("Choose a security or account for this category.")
            : L10n.text("Choose All to see the existing assignments."))
            .font(.caption).foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 100)
      } else {
        VStack(spacing: 0) {
          ForEach(list.entries) { entry in
            let item = entry.assignment
            let asset = entry.asset
            let name = asset?.name ?? L10n.text("Unknown Asset")
            Divider()
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 3) {
                Text(name).lineLimit(2).help(name)
                  .foregroundStyle(asset?.retired == true ? .secondary : .primary)
                if let asset {
                  Text(assetType(asset)).font(.caption).foregroundStyle(.secondary)
                }
              }.frame(maxWidth: .infinity, alignment: .leading)
              if let asset { TaxonomyAssetStatusBadge(asset: asset) }
              TextField(L10n.text("Share in %"), text: percentField(assignment: entry.index))
                .textFieldStyle(.roundedBorder).monospacedDigit()
                .multilineTextAlignment(.trailing).frame(width: 70)
                .focused($focusedField, equals: .assignment(item.vehicleId))
                .accessibilityLabel(L10n.text("Weight for %@ in percent", name))
                .accessibilityIdentifier("classification.assignmentWeight.\(item.vehicleId)")
              Text("%").foregroundStyle(.secondary).accessibilityHidden(true)
              Button(role: .destructive) {
                drafts.removeValue(forKey: draftKey(category: selected.id, vehicle: item.vehicleId))
                update { $0.assignments.remove(at: entry.index) }
              } label: {
                Image(systemName: "trash")
              }
              .buttonStyle(.borderless).accessibilityLabel(L10n.text("Remove Assignment"))
              .accessibilityIdentifier("classification.removeAssignment.\(item.vehicleId)")
            }
            .padding(8)
            .background(asset?.retired == true ? Color.secondary.opacity(0.06) : .clear,
              in: RoundedRectangle(cornerRadius: 8))
          }
        }
      }
      Label(L10n.text("Filtering does not change assignments."), systemImage: "eye")
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private var assignmentList: TaxonomyAssignmentList {
    TaxonomyAssignmentList(document: model.document, assignments: selected.assignments,
      visibility: assignmentVisibility)
  }

  private func assetType(_ asset: TaxonomyAssignmentList.Asset) -> String {
    asset.kind == .account ? L10n.text("Account") : L10n.text("Security")
  }

  private var footer: some View {
    HStack(spacing: 10) {
      if row != nil, !hidesFinancialValues {
        Button(role: .destructive) { deleting = true } label: {
          Label(L10n.text("Delete Classification …"), systemImage: "trash")
        }
        .buttonStyle(.borderless).foregroundStyle(WorkbenchStyle.negative)
      }
      Spacer()
      Button(L10n.text("Cancel"), role: .cancel) { dismiss() }
        .keyboardShortcut(.cancelAction)
      Button(L10n.text("Save"), action: save)
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        .disabled(hidesFinancialValues).accessibilityIdentifier("classification.save")
    }
    .controlSize(.large).padding(.horizontal, 24).padding(.vertical, 18)
  }

  private func card<Content: View>(spacing: CGFloat = 16, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: spacing, content: content)
      .padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorkbenchStyle.panelBorder.opacity(0.6)))
  }

  private func labeledField<Content: View>(
    _ title: String, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.subheadline.weight(.medium))
      content().textFieldStyle(.plain).padding(10)
        .background(WorkbenchStyle.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorkbenchStyle.panelBorder))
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
    let child = Classification(id: UUID().uuidString, name: L10n.text("New Subgroup"), weight: "0")
    update { $0.children.append(child) }
    selection = child.id
    focusedField = .category
  }

  private func addAssignments(_ ids: [String]) {
    guard !hidesFinancialValues else { return }
    // Revalidate each vehicle against the current draft; the picker never mutates weights.
    for id in ids where assignmentList.options.contains(where: { $0.id == id }) {
      let taken = nodes((try? normalized(root)) ?? root).flatMap { $0.0.assignments }.filter {
        $0.vehicleId == id
      }.reduce(Decimal.zero) { $0 + (WorkbenchFormat.decimal($1.weight) ?? 0) }
      let remaining = NSDecimalNumber(decimal: max(0, 10000 - taken)).stringValue
      update { $0.assignments.append(ClassificationAssignment(vehicleId: id, weight: remaining)) }
    }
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
