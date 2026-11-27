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
  private let dashboardDraftProfileIDs: Set<String>
  @Environment(\.dismiss) private var dismiss
  @State private var saving = false
  @State private var profiles: [ChartProfile]
  @State private var set: ChartProfileSet
  @State private var selected: String
  @State private var error: String?
  @State private var stamp: DocumentStamp

  package init(
    model: FeatureModel, initialSet: ChartProfileSet, initialProfileId: String?,
    dashboardDraftProfileIDs: Set<String> = [],
    onSave: @escaping (ChartProfile?) -> Void
  ) {
    self.model = model
    self.onSave = onSave
    self.dashboardDraftProfileIDs = dashboardDraftProfileIDs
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
  private var stale: Bool { stamp != DocumentStamp(model) }

  package var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.text("Chart Profiles")).font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        Text(L10n.text("Manage chart profiles for Performance and Dashboards."))
          .font(.subheadline).foregroundStyle(.secondary)
      }
      .padding(WorkbenchStyle.panelInset)
      Divider()
      ChartProfileEditorFields(profiles: $profiles, set: $set, selected: $selected,
        error: $error, stamp: DocumentStamp(model), request: ReportAnalysisRequest(model),
        dashboardDraftProfileIDs: dashboardDraftProfileIDs)
        .frame(height: 510)
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        if let message = stale ? L10n.text("The project has changed. Reopen chart profiles.") : error {
          Label(message, systemImage: "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
        }
        HStack {
          Spacer()
          Button(L10n.text("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
          Button(L10n.text("Save"), action: save).keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent).disabled(!sameProject || stale)
        }
      }
      .padding(14)
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .frame(width: 760)
    .background(WorkbenchStyle.panel)
    .tint(WorkbenchStyle.accent)
    .onChange(of: model.documentIdentity) { _, _ in if !sameProject { dismiss() } }
    .onChange(of: model.databaseReady) { _, _ in if !sameProject { dismiss() } }
  }

  private func save() {
    guard sameProject, !stale, !saving else { return }
    let profiles = profiles
    let expected = stamp
    let active = selectedIndex.map { profiles[$0] }
    saving = true
    Task {
      defer { saving = false }
      guard sameProject, expected == DocumentStamp(model) else { return }
      if profiles != (model.document.chartProfiles ?? []) {
        guard await model.saveEditorChangesInBackground("Diagrammprofile gespeichert", {
          try ChartProfileDraft.save(profiles, expected: expected, current: expected, to: &$0)
        }) else {
          guard sameProject else { return }
          error = model.error
          model.error = nil
          return
        }
      }
      guard sameProject else { return }
      onSave(active)
      dismiss()
    }
  }
}
