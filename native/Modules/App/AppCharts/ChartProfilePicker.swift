import AppContracts
import AppPresentation
import PortfolioCore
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
      }.accessibilityIdentifier("chart.profile.picker")
    }
  }

  package init(profiles: [ChartProfile], selection: Binding<String>) {
    self.profiles = profiles
    self._selection = selection
  }
}
