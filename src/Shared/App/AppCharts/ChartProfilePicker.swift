import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

package struct ChartProfilePicker: View {
  package let profiles: [ChartProfile]
  @Binding package var selection: String
  private let compact: Bool
  private let inspector: Bool
  private let shortAutomatic: Bool
  private let plainCompactLabel: Bool

  @ViewBuilder
  package var body: some View {
    if inspector {
      Menu {
        profileOptions
      } label: {
        SelectionFieldLabel(title: currentTitle, wraps: true)
      }
      #if os(macOS)
      .menuStyle(.borderlessButton).menuIndicator(.hidden)
      #endif
      .disabled(profiles.isEmpty && selection.isEmpty)
      .accessibilityLabel(L10n.text("Chart Profile"))
      .accessibilityValue(currentTitle)
      .accessibilityIdentifier("chart.profile.picker")
    } else if profiles.isEmpty && selection.isEmpty {
      LabeledContent(L10n.text("Chart Profile"), value: L10n.text("Default"))
    } else if compact {
      Menu {
        profileOptions
      } label: {
        let title = shortAutomatic && selection.isEmpty ? L10n.text("Automatic") : currentTitle
        if plainCompactLabel {
          HStack(spacing: 5) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
              .accessibilityHidden(true)
          }
          .font(.footnote.weight(.medium))
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(minHeight: 44)
          .contentShape(Rectangle())
        } else {
          ChartControlLabel(title, symbol: shortAutomatic ? "square.3.layers.3d" : "chart.xyaxis.line", menu: true)
            .lineLimit(1)
        }
      }
      #if os(macOS)
      .menuStyle(.borderlessButton).menuIndicator(.hidden)
      #endif
      .help(currentTitle)
      .accessibilityLabel(L10n.text("Chart Profile"))
      .accessibilityValue(currentTitle)
      .accessibilityIdentifier("chart.profile.picker")
    } else {
      Picker(L10n.text("Chart Profile"), selection: $selection) {
        ForEach(choices) { Text($0.title).tag($0.id) }
      }.accessibilityIdentifier("chart.profile.picker")
    }
  }

  private var profileOptions: some View {
    ForEach(choices) { choice in
      Button { selection = choice.id } label: {
        if selection == choice.id { Label(choice.title, systemImage: "checkmark") }
        else { Text(choice.title) }
      }
      .accessibilityAddTraits(selection == choice.id ? .isSelected : [])
    }
  }

  private struct Choice: Identifiable {
    let id: String
    let title: String
  }

  private var automaticTitle: String {
    profiles.first.map { L10n.text("Automatic (%@)", $0.name) } ?? L10n.text("Default")
  }

  private var choices: [Choice] {
    var values = [Choice(id: "", title: automaticTitle)]
    if !selection.isEmpty && !profiles.contains(where: { $0.id == selection }) {
      values.append(Choice(id: selection, title: L10n.text("Imported Profile Missing")))
    }
    values += profiles.map { Choice(id: $0.id, title: profileChoiceTitle($0, among: profiles)) }
    return values
  }

  private var currentTitle: String {
    choices.first { $0.id == selection }?.title ?? automaticTitle
  }

  package init(
    profiles: [ChartProfile], selection: Binding<String>, compact: Bool = false, inspector: Bool = false,
    shortAutomatic: Bool = false, plainCompactLabel: Bool = false
  ) {
    self.profiles = profiles
    self._selection = selection
    self.compact = compact
    self.inspector = inspector
    self.shortAutomatic = shortAutomatic
    self.plainCompactLabel = plainCompactLabel
  }
}
