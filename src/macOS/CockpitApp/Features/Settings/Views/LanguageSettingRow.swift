import AppContracts
import DesignSystem
import SwiftUI

package struct LanguageSettingRow: View {
  package var body: some View {
    ActionLine(
      symbol: "globe", title: L10n.text("Language"),
      detail: L10n.text("Applies to all portfolios.")
    ) {
      Picker(L10n.text("Language"), selection: Binding(
        get: { AppLanguage.current }, set: { AppLanguage.select($0) }
      )) {
        ForEach(AppLanguage.allCases) { option in
          Text(option.title).tag(option)
        }
      }
      .labelsHidden()
      .accessibilityIdentifier("interface-language-picker")
    }
  }

  package init() {}
}
