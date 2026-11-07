import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

package struct ChartProfilePicker: View {
  package let profiles: [ChartProfile]
  @Binding package var selection: String

  package var body: some View {
    if profiles.isEmpty && selection.isEmpty {
      LabeledContent(L10n.text("Chart Profile"), value: L10n.text("Default"))
    } else {
      Picker(L10n.text("Chart Profile"), selection: $selection) {
        Text(
          profiles.first.map { L10n.text("Automatic (%@)", $0.name) }
            ?? L10n.text("Default")
        ).tag("")
        if !selection.isEmpty && !profiles.contains(where: { $0.id == selection }) {
          Text(L10n.text("Imported Profile Missing")).tag(selection)
        }
        ForEach(profiles) { profile in
          Text(profileChoiceTitle(profile, among: profiles)).tag(profile.id)
        }
      }
    }
  }

  package init(profiles: [ChartProfile], selection: Binding<String>) {
    self.profiles = profiles
    self._selection = selection
  }
}

package struct ChartProfileManagerButton: View {
  @ObservedObject package var model: FeatureModel
  package let initialSet: ChartProfileSet
  package var initialProfileId: String? = nil
  package var onSave: (ChartProfile?) -> Void = { _ in }
  @State private var presented = false

  package var body: some View {
    Button {
      presented = true
    } label: {
      Label(L10n.text("Chart Profiles"), systemImage: "slider.horizontal.3")
    }
    .disabled(!model.databaseReady)
    .sheet(isPresented: $presented) {
      ChartProfilesSheet(
        model: model, initialSet: initialSet, initialProfileId: initialProfileId, onSave: onSave)
    }
  }

  package init(model: FeatureModel, initialSet: ChartProfileSet, initialProfileId: String? = nil, onSave: @escaping (ChartProfile?) -> Void = { _ in }) {
    self.model = model
    self.initialSet = initialSet
    self.initialProfileId = initialProfileId
    self.onSave = onSave
  }
}

package struct ChartProfilesSheet: View {
  @ObservedObject package var model: FeatureModel
  package let onSave: (ChartProfile?) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var profiles: [ChartProfile]
  @State private var set: ChartProfileSet
  @State private var selected: String
  @State private var addID = ""
  @State private var search = ""
  @State private var deleting: ChartProfile?
  @State private var error: String?
  @State private var stamp: DocumentStamp

  package init(
    model: FeatureModel, initialSet: ChartProfileSet, initialProfileId: String?,
    onSave: @escaping (ChartProfile?) -> Void
  ) {
    self.model = model
    self.onSave = onSave
    _stamp = State(initialValue: DocumentStamp(model))
    _profiles = State(initialValue: model.document.chartProfiles ?? [])
    _set = State(initialValue: initialSet)
    _selected = State(initialValue: initialProfileId ?? "")
  }

  private var availableProfiles: [ChartProfile] { profiles.filter { $0.set == set } }

  private var selectedIndex: Int? {
    profiles.firstIndex { $0.set == set && $0.id == selected }
      ?? profiles.firstIndex { $0.set == set }
  }

  private var sameProject: Bool { model.databaseReady && stamp.identity == model.documentIdentity }

  package var body: some View {
    SheetLayout(
      title: L10n.text("Chart Profiles"),
      subtitle: L10n.text("Profiles are available in dashboards and the return view."),
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      Picker(L10n.text("Chart Type"), selection: $set) {
        ForEach(ChartProfileSet.allCases, id: \.self) { Text($0.title).tag($0) }
      }.pickerStyle(.segmented)
      if let index = selectedIndex {
        Picker(
          L10n.text("Profile"),
          selection: Binding(get: { profiles[index].id }, set: { selected = $0 })
        ) {
          ForEach(availableProfiles) { profile in
            Text(profileChoiceTitle(profile, among: availableProfiles)).tag(
              profile.id)
          }
        }
        let profile = profiles[index]
        let editable = ChartProfileDraft.isEditable(profile, in: model.document)
        profileCommands(profile, editable: editable)
        profileFields(index, profile: profile, editable: editable)
      } else {
        Text(L10n.text("No custom profiles are saved for this chart type."))
          .font(.callout).foregroundStyle(.secondary)
        Button(L10n.text("New Profile"), action: create)
      }
    }
    .confirmationDialog(
      L10n.text("Delete Chart Profile?"), isPresented: deletionRequested, presenting: deleting
    ) { profile in
      Button(L10n.text("Delete"), role: .destructive) { remove(profile) }
    } message: { profile in
      Text(L10n.text("“%@” will be removed when you save.", profile.name))
    }
    .onChange(of: set) { _, _ in resetSeriesPicker() }
    .onChange(of: selected) { _, _ in resetSeriesPicker() }
    .onChange(of: model.documentIdentity) { _, _ in if !sameProject { dismiss() } }
    .onChange(of: model.databaseReady) { _, _ in if !sameProject { dismiss() } }
  }

  private var deletionRequested: Binding<Bool> {
    Binding(
      get: { deleting != nil },
      set: { if !$0 { deleting = nil } })
  }

  private func profileCommands(_ profile: ChartProfile, editable: Bool) -> some View {
    HStack {
      Button(L10n.text("New Profile"), action: create)
      Button(L10n.text("Duplicate", key: "dashboard.duplicate")) { duplicate(profile) }.disabled(
        !editable)
      Spacer()
      Button(L10n.text("Delete …"), role: .destructive) { deleting = profile }.disabled(!editable)
    }
    .buttonStyle(.bordered)
  }

  @ViewBuilder private func profileFields(_ index: Int, profile: ChartProfile, editable: Bool)
    -> some View
  {
    if editable {
      TextField(L10n.text("Profile Name"), text: $profiles[index].name)
    } else {
      LabeledContent(L10n.text("Profile Name"), value: profile.name)
      Text(L10n.text("This profile contains protected imported series, styles or metadata."))
        .font(.caption).foregroundStyle(.secondary)
    }
    let rows = chartProfileSeries(ChartProfileDraft.withDefaults(profile))
    let options = ChartProfileDraft.options(set, in: model.document)
    Section(L10n.text("Chart Series")) {
      if profile.seriesWire.isEmpty {
        Text(L10n.text("This profile uses the default series."))
          .font(.callout).foregroundStyle(.secondary)
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { offset, row in
        seriesRow(
          row, offset: offset, count: rows.count, title: options.first { $0.id == row.id }?.title,
          profileID: profile.id, editable: editable)
      }
      if editable && rows.count == 1 && rows.first?.visible != nil {
        Text(L10n.text("Hide the last series to keep the chart empty."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if editable && rows.contains(where: { $0.visible == nil }) {
        Text(L10n.text("Older series without a visibility field retain their existing display."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if editable {
        let existing = Set(rows.map(\.id))
        let offered = options.filter {
          !existing.contains($0.id) && $0.matches(search)
            && (set != .performance || visibility.includes(retired: $0.retired))
        }
        if set == .performance {
          TextField(L10n.text("Search Benchmarks"), text: $search)
        }
        Picker(L10n.text("Add Series"), selection: $addID) {
          Text(L10n.text("Please select")).tag("")
          if !addID.isEmpty && !offered.contains(where: { $0.id == addID }) {
            Text(L10n.text("Selection Outside Search Results")).tag(addID)
          }
          ForEach(offered) { Text($0.title).tag($0.id) }
        }
        Button(L10n.text("Add Series")) {
          change(profile.id) { try ChartProfileDraft.add(addID, to: &$0, in: model.document) }
          addID = ""
        }
        .disabled(!offered.contains(where: { $0.id == addID }))
      }
    }
  }

  private func seriesRow(
    _ row: ChartProfileSeries, offset: Int, count: Int, title: String?, profileID: String,
    editable: Bool
  ) -> some View {
    let label = title ?? (row.id.isEmpty ? L10n.text("Imported Series") : row.id)
    return HStack(spacing: 7) {
      if editable, let visible = row.visible {
        Toggle(
          label,
          isOn: Binding(
            get: { visible },
            set: { value in
              change(profileID) {
                try ChartProfileDraft.setVisibility(
                  value, at: offset, in: &$0, document: model.document)
              }
            }))
      } else {
        Text(label).lineLimit(2)
      }
      Spacer(minLength: 0)
      if editable {
        moveButton(profileID, offset: offset, direction: -1, enabled: offset > 0)
        moveButton(profileID, offset: offset, direction: 1, enabled: offset < count - 1)
        Button {
          change(profileID) {
            try ChartProfileDraft.remove(offset, from: &$0, in: model.document)
          }
        } label: {
          Image(systemName: "minus.circle")
        }
        .accessibilityLabel(L10n.text("Remove Series %@", label))
        .disabled(count == 1)
      }
    }.buttonStyle(.borderless)
  }

  private func moveButton(_ id: String, offset: Int, direction: Int, enabled: Bool) -> some View {
    let label =
      direction < 0
      ? L10n.text("Move series up") : L10n.text("Move series down")
    return Button {
      change(id) {
        try ChartProfileDraft.move(offset, offset: direction, in: &$0, document: model.document)
      }
    } label: {
      Image(systemName: direction < 0 ? "arrow.up" : "arrow.down")
    }
    .accessibilityLabel(label).help(label).disabled(!enabled)
  }

  private func resetSeriesPicker() {
    addID = ""
    search = ""
    error = nil
  }

  private func suggestedName(_ base: String) -> String {
    let names = Set(availableProfiles.map(\.name))
    var name = base
    var number = 2
    while names.contains(name) {
      name = "\(base) \(number)"
      number += 1
    }
    return name
  }

  private func create() {
    let profile = ChartProfileDraft.create(set, name: suggestedName("Neues Profil"))
    profiles.append(profile)
    selected = profile.id
  }

  private func duplicate(_ profile: ChartProfile) {
    do {
      let copy = try ChartProfileDraft.duplicate(
        profile, name: suggestedName(profile.name + " – Kopie"), in: model.document)
      profiles.append(copy)
      selected = copy.id
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func remove(_ profile: ChartProfile) {
    do {
      if (model.document.chartProfiles ?? []).contains(where: { $0.id == profile.id }) {
        try validateChartProfileRemoval(profile.id, from: model.document)
      }
      profiles.removeAll { $0.id == profile.id }
      selected = ""
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func change(_ id: String, _ operation: (inout ChartProfile) throws -> Void) {
    guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
    do {
      try operation(&profiles[index])
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func save() {
    guard sameProject else { return }
    let active = selectedIndex.map { profiles[$0] }
    if profiles != (model.document.chartProfiles ?? []) {
      let current = DocumentStamp(model)
      guard
        model.updateDocument(
          "Diagrammprofile gespeichert",
          {
            try ChartProfileDraft.save(profiles, expected: stamp, current: current, to: &$0)
          })
      else {
        error = model.error
        return
      }
    }
    onSave(active)
    dismiss()
  }
}

package func profileChoiceTitle(
  _ profile: ChartProfile, among profiles: [ChartProfile]
) -> String {
  profiles.filter { $0.name == profile.name }.count > 1
    ? "\(profile.name) · \(profile.id)" : profile.name
}
