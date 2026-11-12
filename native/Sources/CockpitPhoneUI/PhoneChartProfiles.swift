import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneChartProfiles: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var expected: DocumentStamp
  @State private var profiles: [ChartProfile]
  @State private var set: ChartProfileSet
  @State private var selected: String
  @State private var error: String?
  let onSave: (ChartProfile?) -> Void
  let close: () -> Void

  init(document: PortfolioDocument, stamp: DocumentStamp, initialSet: ChartProfileSet,
       initialProfileId: String?, onSave: @escaping (ChartProfile?) -> Void, close: @escaping () -> Void) {
    _expected = State(initialValue: stamp)
    _profiles = State(initialValue: document.chartProfiles ?? [])
    _set = State(initialValue: initialSet)
    _selected = State(initialValue: initialProfileId ?? "")
    self.onSave = onSave
    self.close = close
  }

  var body: some View {
    PhoneCard {
      ChartProfileEditorFields(profiles: $profiles, set: $set, selected: $selected,
        error: $error, document: model.document)
        .padding(13)
    }
    if let error {
      Text(error).font(.subheadline).foregroundStyle(.red)
    }
    PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: save)
      .accessibilityIdentifier("phone.profiles.save").disabled(model.stamp != expected)
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
  }

  private func save() {
    guard model.session.requireCurrentDocument(expected) else { return }
    let profile = profiles.first { $0.set == set && $0.id == selected } ?? profiles.first { $0.set == set }
    if profiles == (model.document.chartProfiles ?? []) {
      onSave(profile)
      return
    }
    let current = model.stamp
    if model.session.updateDocument("Diagrammprofile gespeichert", statusMessage: nil, {
      try ChartProfileDraft.save(profiles, expected: expected, current: current, to: &$0)
    }) { onSave(profile) }
  }
}
