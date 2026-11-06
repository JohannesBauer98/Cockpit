import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
  case german = "de"
  case english = "en"

  static let defaultLanguage: Self = .english
  static let preferenceKey = "interfaceLanguage"
  static let current = preferred()

  var id: String { rawValue }

  var title: String {
    switch self {
    case .german: "Deutsch"
    case .english: "English"
    }
  }

  var locale: Locale {
    Locale(identifier: self == .german ? "de_DE" : "en_GB")
  }

  static func preferred(in defaults: UserDefaults = .standard) -> Self {
    defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? defaultLanguage
  }

  func translationBundle(in resources: Bundle) -> Bundle? {
    resources.url(forResource: rawValue, withExtension: "lproj").flatMap(Bundle.init(url:))
  }
}

enum L10n {
  private static let translationBundle = AppLanguage.current.translationBundle(in: .module)

  static func text(_ english: String, _ arguments: CVarArg..., key: String? = nil) -> String {
    let format =
      AppLanguage.current == .german
      ? translationBundle?.localizedString(forKey: key ?? english, value: english, table: nil) ?? english
      : english
    return formatted(format, arguments)
  }

  // Some import labels and stored history descriptions still carry German text.
  static func legacyText(_ source: String, _ arguments: CVarArg...) -> String {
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
