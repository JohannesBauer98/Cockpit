import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
  case german = "de"
  case english = "en"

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
    defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .german
  }

  func translationBundle(in resources: Bundle) -> Bundle? {
    guard self == .english else { return nil }
    return resources.url(forResource: rawValue, withExtension: "lproj").flatMap(Bundle.init(url:))
  }
}

enum L10n {
  private static let englishBundle: Bundle? = {
    #if SWIFT_PACKAGE
      let resources = Bundle.module
    #else
      let resources = Bundle.main
    #endif
    return AppLanguage.current.translationBundle(in: resources)
  }()

  static func text(_ german: String, _ arguments: CVarArg..., key: String? = nil) -> String {
    let format =
      englishBundle?.localizedString(forKey: key ?? german, value: german, table: nil)
      ?? german
    guard !arguments.isEmpty else { return format }
    return String(format: format, locale: AppLanguage.current.locale, arguments: arguments)
  }
}
