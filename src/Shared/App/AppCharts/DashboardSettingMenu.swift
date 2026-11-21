import SwiftUI

/// Displays a setting's full value, even when the inspector is narrow.
struct DashboardSettingMenu: View {
  let title: String
  let valueTitle: String
  var symbol: String? = nil
  var stacked = false
  let options: [(String, String)]
  @Binding var selection: String

  var body: some View {
    if stacked {
      VStack(alignment: .leading, spacing: 5) { label; field }
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) {
          label.fixedSize(horizontal: true, vertical: false)
          field.frame(minWidth: 140)
        }
        VStack(alignment: .leading, spacing: 5) { label; field }
      }
    }
  }

  private var label: some View {
    Text(title).font(.subheadline).accessibilityHidden(true)
  }

  private var field: some View {
    Menu {
      ForEach(options, id: \.0) { option in
        Button { selection = option.0 } label: {
          if selection == option.0 { Label(option.1, systemImage: "checkmark") }
          else { Text(option.1) }
        }
      }
    } label: {
      SelectionFieldLabel(title: valueTitle, symbol: symbol, wraps: true)
    }
    #if os(macOS)
    .menuStyle(.borderlessButton).menuIndicator(.hidden)
    #endif
    .accessibilityLabel(title)
    .accessibilityValue(valueTitle)
  }
}
