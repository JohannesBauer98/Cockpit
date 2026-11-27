import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneChartProfiles: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var saving = false
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var expected: DocumentStamp
  @State private var profiles: [ChartProfile]
  @State private var set: ChartProfileSet
  @State private var selected: String
  @State private var error: String?
  private let dashboardDraftProfileIDs: Set<String>
  let onSave: (ChartProfile?) -> Void

  init(document: PortfolioDocument, stamp: DocumentStamp, initialSet: ChartProfileSet,
       initialProfileId: String?, dashboardDraftProfileIDs: Set<String> = [],
       onSave: @escaping (ChartProfile?) -> Void) {
    _expected = State(initialValue: stamp)
    _profiles = State(initialValue: document.chartProfiles ?? [])
    _set = State(initialValue: initialSet)
    _selected = State(initialValue: initialProfileId ?? "")
    self.dashboardDraftProfileIDs = dashboardDraftProfileIDs
    self.onSave = onSave
  }

  private var stale: Bool { model.stamp != expected }

  var body: some View {
    PhoneTaskLayout {
      Text(L10n.text("Manage chart profiles for Performance and Dashboards."))
        .font(.subheadline).foregroundStyle(.secondary)
      ChartProfileEditorFields(profiles: $profiles, set: $set, selected: $selected,
        error: $error, stamp: model.stamp,
        request: ReportAnalysisRequest(
          document: model.document, scope: model.reportScopeSelection, options: model.options),
        dashboardDraftProfileIDs: dashboardDraftProfileIDs)
    } footer: {
      if let message = stale ? L10n.text("The project has changed. Reopen chart profiles.") : error {
        Text(message).font(.subheadline).foregroundStyle(.red)
          .lineLimit(typeSize.isAccessibilitySize ? 2 : 3)
      }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: { Task { await save() } })
        .accessibilityIdentifier("phone.profiles.save").disabled(stale)
    }.disabled(saving)
  }

  private func save() async {
    guard !saving, model.session.requireCurrentDocument(expected) else { return }
    let profile = profiles.first { $0.set == set && $0.id == selected } ?? profiles.first { $0.set == set }
    if profiles == (model.document.chartProfiles ?? []) {
      onSave(profile)
      return
    }
    saving = true
    defer { saving = false }
    let current = model.stamp
    if await model.session.saveEditorChangesInBackground("Diagrammprofile gespeichert", statusMessage: nil, {
      try ChartProfileDraft.save(profiles, expected: expected, current: current, to: &$0)
    }) {
      onSave(profile)
    } else {
      error = model.error
    }
  }
}
