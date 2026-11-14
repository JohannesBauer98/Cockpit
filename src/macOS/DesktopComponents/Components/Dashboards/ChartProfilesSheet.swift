import DesignSystem
import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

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
  @State private var profiles: [ChartProfile]
  @State private var set: ChartProfileSet
  @State private var selected: String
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
      ChartProfileEditorFields(profiles: $profiles, set: $set, selected: $selected,
        error: $error, document: model.document)
    }
    .onChange(of: model.documentIdentity) { _, _ in if !sameProject { dismiss() } }
    .onChange(of: model.databaseReady) { _, _ in if !sameProject { dismiss() } }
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
