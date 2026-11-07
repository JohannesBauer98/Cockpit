import Foundation

package enum AppLanguage: String, CaseIterable, Identifiable {
  case german = "de"
  case english = "en"

  package static let defaultLanguage: Self = .english
  package static let preferenceKey = "interfaceLanguage"
  package static let current = preferred()

  package var id: String { rawValue }

  package var title: String {
    switch self {
    case .german: "Deutsch"
    case .english: "English"
    }
  }

  package var locale: Locale {
    Locale(identifier: self == .german ? "de_DE" : "en_GB")
  }

  package static func preferred(in defaults: UserDefaults = .standard) -> Self {
    defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? defaultLanguage
  }

  package func translationBundle(in resources: Bundle) -> Bundle? {
    resources.url(forResource: rawValue, withExtension: "lproj").flatMap(Bundle.init(url:))
  }
}

package enum L10n {
  private static let translationBundle = AppLanguage.current.translationBundle(in: .module)

  package static func text(_ english: String, _ arguments: CVarArg..., key: String? = nil) -> String
  {
    let format =
      AppLanguage.current == .german
      ? translationBundle?.localizedString(forKey: key ?? english, value: english, table: nil)
        ?? english
      : english
    return formatted(format, arguments)
  }

  // Some import labels and stored history descriptions still carry German text.
  package static func legacyText(_ source: String, _ arguments: CVarArg...) -> String {
    let format =
      AppLanguage.current == .english
      ? translationBundle?.localizedString(forKey: source, value: source, table: "Legacy") ?? source
      : source
    return formatted(format, arguments)
  }

  private static func formatted(_ format: String, _ arguments: [CVarArg]) -> String {
    guard !arguments.isEmpty else { return format }
    return String(format: format, locale: AppLanguage.current.locale, arguments: arguments)
  }
}
