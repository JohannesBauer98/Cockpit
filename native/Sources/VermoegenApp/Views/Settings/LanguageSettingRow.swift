import SwiftUI

struct LanguageSettingRow: View {
  @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.defaultLanguage

  var body: some View {
    ActionLine(
      symbol: "globe", title: L10n.text("Language"),
      detail: L10n.text("The selected language takes effect the next time you open the app.")
    ) {
      Picker(L10n.text("Language"), selection: $language) {
        ForEach(AppLanguage.allCases) { option in
          Text(option.title).tag(option)
        }
      }
      .labelsHidden()
      .accessibilityIdentifier("interface-language-picker")
    }
  }
}
