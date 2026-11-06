import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct ChartProfilePicker: View {
  let profiles: [ChartProfile]
  @Binding var selection: String

  var body: some View {
    if profiles.isEmpty && selection.isEmpty {
      LabeledContent(L10n.text("Diagrammprofil"), value: L10n.text("Standard"))
    } else {
      Picker(L10n.text("Diagrammprofil"), selection: $selection) {
        Text(
          profiles.first.map { L10n.text("Automatisch (%@)", $0.name) }
            ?? L10n.text("Standard")
        ).tag("")
        if !selection.isEmpty && !profiles.contains(where: { $0.id == selection }) {
          Text(L10n.text("Importiertes Profil fehlt")).tag(selection)
        }
        ForEach(profiles) { profile in
          Text(profileChoiceTitle(profile, among: profiles)).tag(profile.id)
        }
      }
    }
  }
}

struct ChartProfileManagerButton: View {
  @ObservedObject var model: AppModel
  let initialSet: ChartProfileSet
  var initialProfileId: String? = nil
  var onSave: (ChartProfile?) -> Void = { _ in }
  @State private var presented = false

  var body: some View {
    Button {
      presented = true
    } label: {
      Label(L10n.text("Diagrammprofile"), systemImage: "slider.horizontal.3")
    }
    .disabled(!model.databaseReady)
    .sheet(isPresented: $presented) {
      ChartProfilesSheet(
        model: model, initialSet: initialSet, initialProfileId: initialProfileId, onSave: onSave)
    }
  }
}

private struct ChartProfilesSheet: View {
  @ObservedObject var model: AppModel
  let onSave: (ChartProfile?) -> Void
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

  init(
    model: AppModel, initialSet: ChartProfileSet, initialProfileId: String?,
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

  var body: some View {
    SheetLayout(
      title: L10n.text("Diagrammprofile"),
      subtitle: L10n.text("Profile stehen im Dashboard und in der Renditeansicht zur Auswahl."),
      error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() }, submit: save
    ) {
      Picker(L10n.text("Diagrammart"), selection: $set) {
        ForEach(ChartProfileSet.allCases, id: \.self) { Text($0.title).tag($0) }
      }.pickerStyle(.segmented)
      if let index = selectedIndex {
        Picker(
          L10n.text("Profil"),
          selection: Binding(get: { profiles[index].id }, set: { selected = $0 })
        ) {
          ForEach(availableProfiles) { profile in
            Text(profileChoiceTitle(profile, among: availableProfiles)).tag(profile.id)
          }
        }
        let profile = profiles[index]
        let editable = ChartProfileDraft.isEditable(profile, in: model.document)
        profileCommands(profile, editable: editable)
        profileFields(index, profile: profile, editable: editable)
      } else {
        Text(L10n.text("Für diese Diagrammart sind noch keine eigenen Profile gespeichert."))
          .font(.callout).foregroundStyle(.secondary)
        Button(L10n.text("Neues Profil"), action: create)
      }
    }
    .confirmationDialog(
      L10n.text("Diagrammprofil löschen?"), isPresented: deletionRequested, presenting: deleting
    ) { profile in
      Button(L10n.text("Löschen"), role: .destructive) { remove(profile) }
    } message: { profile in
      Text(L10n.text("„%@“ wird beim Speichern entfernt.", profile.name))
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
      Button(L10n.text("Neues Profil"), action: create)
      Button(L10n.text("Duplizieren")) { duplicate(profile) }.disabled(!editable)
      Spacer()
      Button(L10n.text("Löschen …"), role: .destructive) { deleting = profile }.disabled(!editable)
    }
    .buttonStyle(.bordered)
  }

  @ViewBuilder private func profileFields(_ index: Int, profile: ChartProfile, editable: Bool)
    -> some View
  {
    if editable {
      TextField(L10n.text("Profilname"), text: $profiles[index].name)
    } else {
      LabeledContent(L10n.text("Profilname"), value: profile.name)
      Text(L10n.text("Importierte Reihen, Stile oder Metadaten dieses Profils sind geschützt."))
        .font(.caption).foregroundStyle(.secondary)
    }
    let rows = chartProfileSeries(ChartProfileDraft.withDefaults(profile))
    let options = ChartProfileDraft.options(set, in: model.document)
    Section(L10n.text("Diagrammreihen")) {
      if profile.seriesWire.isEmpty {
        Text(L10n.text("Dieses Profil verwendet die Standardreihen."))
          .font(.callout).foregroundStyle(.secondary)
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { offset, row in
        seriesRow(
          row, offset: offset, count: rows.count, title: options.first { $0.id == row.id }?.title,
          profileID: profile.id, editable: editable)
      }
      if editable && rows.count == 1 && rows.first?.visible != nil {
        Text(L10n.text("Blende die letzte Reihe aus, wenn das Diagramm leer bleiben soll."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if editable && rows.contains(where: { $0.visible == nil }) {
        Text(L10n.text("Bei älteren Reihen ohne Sichtbarkeitsfeld bleibt die Anzeige unverändert."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if editable {
        let existing = Set(rows.map(\.id))
        let offered = options.filter {
          !existing.contains($0.id) && $0.matches(search)
            && (set != .performance || visibility.includes(retired: $0.retired))
        }
        if set == .performance {
          TextField(L10n.text("Benchmarks suchen"), text: $search)
        }
        Picker(L10n.text("Reihe hinzufügen"), selection: $addID) {
          Text(L10n.text("Bitte wählen")).tag("")
          if !addID.isEmpty && !offered.contains(where: { $0.id == addID }) {
            Text(L10n.text("Auswahl außerhalb der Suche")).tag(addID)
          }
          ForEach(offered) { Text($0.title).tag($0.id) }
        }
        Button(L10n.text("Reihe hinzufügen")) {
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
    let label = title ?? (row.id.isEmpty ? L10n.text("Importierte Reihe") : row.id)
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
        .accessibilityLabel(L10n.text("Reihe %@ entfernen", label))
        .disabled(count == 1)
      }
    }.buttonStyle(.borderless)
  }

  private func moveButton(_ id: String, offset: Int, direction: Int, enabled: Bool) -> some View {
    let label =
      direction < 0
      ? L10n.text("Reihe nach oben verschieben") : L10n.text("Reihe nach unten verschieben")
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

private func profileChoiceTitle(_ profile: ChartProfile, among profiles: [ChartProfile]) -> String {
  profiles.filter { $0.name == profile.name }.count > 1
    ? "\(profile.name) · \(profile.id)" : profile.name
}
