import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneTaxonomyEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var original: Taxonomy?
  @State private var project: UUID
  let onSave: @MainActor (String) -> Void
  let close: @MainActor () -> Void
  @State private var name: String
  @State private var root: Classification
  @State private var selection: String
  @State private var weights = TaxonomyWeights()
  @State private var visibility = AssetVisibility.active
  @State private var assetType = TaxonomyAssignmentList.AssetType.all
  @State private var search = ""
  @State private var choosingAssets = false
  @State private var deleting = false
  @State private var saving = false
  @State private var isVisible = false

  init(original: Taxonomy?, stamp: DocumentStamp, onSave: @escaping @MainActor (String) -> Void,
       close: @escaping @MainActor () -> Void) {
    _original = State(initialValue: original)
    _project = State(initialValue: stamp.identity)
    self.onSave = onSave
    self.close = close
    let tree = original?.root ?? Classification(id: UUID().uuidString, name: "Gesamt", weight: "10000")
    _root = State(initialValue: tree)
    _selection = State(initialValue: tree.id)
    _name = State(initialValue: original?.name ?? "")
  }

  private var selected: Classification { taxonomyNodes(root).first { $0.0.id == selection }?.0 ?? root }
  private var assignments: TaxonomyAssignmentList {
    .init(document: model.document, assignments: selected.assignments, visibility: visibility)
  }

  var body: some View {
    if saving && model.session.portfolioWritePhase == nil {
      PhoneCard {
        HStack(spacing: 10) {
          ProgressView().accessibilityHidden(true)
          Text(L10n.text("Saving classification…")).font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
      }.accessibilityIdentifier("phone.taxonomy.saving")
    }
    FinancialContent(minHeight: 96) {
      PhoneCard { PhoneField(label: L10n.text("Classification Name"), value: $name).padding(13) }
      PhoneSection(L10n.text("Category")) { category }
      PhoneSection(L10n.text("Assign Securities & Accounts")) { assignmentSection }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: save)
        .disabled(WorkbenchFormat.trimmed(name).isEmpty)
      if original != nil {
        Button(L10n.text("Delete Classification"), role: .destructive) { deleting = true }
          .buttonStyle(.bordered)
          .confirmationDialog(L10n.text("Delete Classification"), isPresented: $deleting, titleVisibility: .visible) {
            Button(L10n.text("Delete Classification"), role: .destructive, action: delete)
          }
      }
    }
    .disabled(saving)
    .onAppear { isVisible = true }
    .onDisappear { isVisible = false }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .disabled(saving)
  }

  private var category: some View {
    PhoneCard {
      Picker(L10n.text("Category"), selection: $selection) {
        ForEach(taxonomyNodes(root), id: \.0.id) { node, depth in
          Text(String(repeating: "› ", count: min(depth, 5)) + node.name).tag(node.id)
        }
      }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.taxonomy.category")
        .onChange(of: selection) {
          search = ""
          choosingAssets = false
        }
      PhoneField(label: L10n.text("Category Name"), value: Binding(
        get: { selected.name }, set: { name in update { $0.name = name } })).padding(13)
      PhoneField(label: L10n.text("Target Weight in %"),
        value: weight(selected.weight), decimal: true, showsKeyboardDone: true).padding(13)
      Button {
        let parent = root.id
        selection = addTaxonomyCategory(to: &root, under: parent)
      } label: {
        Label(L10n.text("Create Main Category"), systemImage: "plus")
      }.phoneControlRow().accessibilityIdentifier("phone.taxonomy.addMainCategory")
      if selection == root.id, canUseRootAsMainTaxonomyCategory(root) {
        Button(L10n.text("Use “%@” as a Main Category", selected.name)) {
          useRootAsMainTaxonomyCategory(&root, drafts: &weights.drafts)
          choosingAssets = false
        }.phoneControlRow().accessibilityIdentifier("phone.taxonomy.useRootAsMainCategory")
      }
      if selection != root.id {
        Button {
          selection = addTaxonomyCategory(to: &root, under: selection)
        } label: {
          Label(L10n.text("Create Subcategory"), systemImage: "folder.badge.plus")
        }.phoneControlRow()
        Menu {
          TaxonomyCategoryMoveActions(root: root, categoryID: selection) { placement in
            placement.move(selection, in: &root)
          }
        } label: {
          Label(L10n.text("Move Category"), systemImage: "arrow.up.arrow.down")
        }.phoneControlRow().accessibilityIdentifier("phone.taxonomy.moveCategory")
        Button(L10n.text("Remove Subgroup"), role: .destructive) {
          removeTaxonomyCategory(&root, id: selection)
          selection = root.id
        }.phoneControlRow()
      }
    }
  }

  private var assignmentSection: some View {
    PhoneCard {
      Picker(L10n.text("Status"), selection: $visibility) {
        Text(L10n.text("Active")).tag(AssetVisibility.active)
        Text(L10n.text("Inactive")).tag(AssetVisibility.inactive)
        Text(L10n.text("All")).tag(AssetVisibility.all)
      }.pickerStyle(.segmented).controlSize(.small).phoneControlRow()
      if assignments.hiddenCount > 0 {
        Text(L10n.text("Filtering does not change assignments."))
          .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 13)
      }
      ForEach(assignments.entries) { entry in
        let asset = entry.asset?.name ?? L10n.text("Unknown Asset")
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(asset).font(.subheadline.weight(.semibold))
            Spacer()
            Button(role: .destructive) {
              let vehicle = entry.assignment.vehicleId
              weights.drafts.removeValue(forKey: TaxonomyWeights.key(category: selection, vehicle: vehicle))
              update { $0.assignments.remove(at: entry.index) }
            } label: {
              Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel(L10n.text("Remove Assignment"))
          }
          PhoneField(label: L10n.text("Weight for %@ in percent", asset),
            value: weight(entry.assignment.weight, vehicle: entry.assignment.vehicleId),
            decimal: true, showsKeyboardDone: true)
        }.padding(.horizontal, 13).padding(.bottom, 13)
        Divider()
      }
      DisclosureGroup(isExpanded: $choosingAssets) {
        PhoneField(label: L10n.text("Search"), value: $search).padding(.vertical, 6)
        Picker(L10n.text("Asset type"), selection: $assetType) {
          Text(L10n.text("All")).tag(TaxonomyAssignmentList.AssetType.all)
          Text(L10n.text("Securities")).tag(TaxonomyAssignmentList.AssetType.securities)
          Text(L10n.text("Accounts")).tag(TaxonomyAssignmentList.AssetType.accounts)
        }
        let matches = assignments.matchingOptions(search: search, type: assetType)
        if matches.isEmpty {
          Text(L10n.text("No matching assets")).font(.caption).foregroundStyle(.secondary)
        } else {
          LazyVStack(alignment: .leading) {
            ForEach(matches) { asset in
              Button {
                let remaining = weights.availableWeight(for: asset.id, in: root)
                update { $0.assignments.append(.init(vehicleId: asset.id, weight: remaining)) }
              } label: {
                PhoneRow(title: asset.name, detail: asset.searchDetail,
                  symbol: asset.kind == .account ? "building.columns" : "chart.line.uptrend.xyaxis")
              }.buttonStyle(.plain)
            }
          }
        }
      } label: {
        Label(L10n.text("Add assignments"), systemImage: "plus")
      }.padding(.horizontal, 13).padding(.vertical, 7)
        .accessibilityIdentifier("phone.taxonomy.add-assignments")
    }
  }

  private func weight(_ raw: String?, vehicle: String? = nil) -> Binding<String> {
    let id = selection
    let key = TaxonomyWeights.key(category: id, vehicle: vehicle)
    return Binding(get: { weights.text(raw, category: id, vehicle: vehicle) },
      set: { weights.drafts[key] = $0 })
  }

  private func update(_ action: (inout Classification) -> Void) {
    updateTaxonomyCategory(&root, id: selection, action)
  }

  private func save() {
    let id = original?.id ?? UUID().uuidString
    let name = name
    let root = root
    let weights = weights
    performWrite("Klassifizierung gespeichert", update: { taxonomies in
      let value = try weights.validatedTaxonomy(id: id, name: name, root: root)
      if let index = taxonomies.firstIndex(where: { $0.id == id }) {
        taxonomies[index] = value
      } else {
        taxonomies.append(value)
      }
    }) { onSave(id) }
  }

  private func delete() {
    guard let id = original?.id else { return }
    performWrite("Klassifizierung gelöscht", update: { $0.removeAll { $0.id == id } }, onSuccess: close)
  }

  private func performWrite(_ description: String, update: @escaping @Sendable (inout [Taxonomy]) throws -> Void,
                            onSuccess: @escaping @MainActor () -> Void) {
    guard !hidden, !saving else { return }
    saving = true
    choosingAssets = false
    Task { @MainActor in
      defer { saving = false }
      let saved = await model.session.updateTaxonomyInBackground(project: project, original: original,
        description: description, update)
      if saved, isVisible {
        onSuccess()
      }
    }
  }
}
