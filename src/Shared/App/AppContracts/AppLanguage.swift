import Foundation
import Observation
import os

package enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
  case german = "de"
  case english = "en"

  package static let defaultLanguage: Self = .english
  package static let preferenceKey = "interfaceLanguage"
  private static let selection = LanguageSelection()
  package static var current: Self { selection.language }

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

  @MainActor package static func select(_ language: Self, in defaults: UserDefaults = .standard) {
    selection.select(language, in: defaults)
  }

  package func translationBundle(in resources: Bundle) -> Bundle? {
    resources.url(forResource: rawValue, withExtension: "lproj").flatMap(Bundle.init(url:))
  }
}

private final class LanguageSelection: Observable, Sendable {
  private let registrar = ObservationRegistrar()
  // Load the launch preference once. Background work can also read the live selection.
  private let selectedLanguage = OSAllocatedUnfairLock(initialState: AppLanguage.preferred())

  var language: AppLanguage {
    registrar.access(self, keyPath: \.language)
    return selectedLanguage.withLock { $0 }
  }

  @MainActor func select(_ language: AppLanguage, in defaults: UserDefaults) {
    guard language != self.language else { return }
    registrar.withMutation(of: self, keyPath: \.language) {
      selectedLanguage.withLock { $0 = language }
      defaults.set(language.rawValue, forKey: AppLanguage.preferenceKey)
    }
  }
}

package enum L10n {
  package static let resourceBundleName = "Cockpit_AppContracts"

  private static let germanBundle = AppLanguage.german.translationBundle(in: resources)
  private static let englishBundle = AppLanguage.english.translationBundle(in: resources)

  /// The localization resources of this module.
  ///
  /// SwiftPM's command-line `Bundle.module` accessor only searches the application
  /// root and its own build directory, so a packaged app built elsewhere traps.
  /// Look in the app's `Contents/Resources` first and keep `Bundle.module` for
  /// development runs from the build directory.
  package static let resources: Bundle =
    packagedResources(in: .main) ?? .module

  package static func packagedResources(in application: Bundle) -> Bundle? {
    application.url(forResource: resourceBundleName, withExtension: "bundle")
      .flatMap(Bundle.init(url:))
  }

  package static func text(_ english: String, _ arguments: CVarArg..., key: String? = nil) -> String
  {
    let language = AppLanguage.current
    let format =
      language == .german
      ? germanBundle?.localizedString(forKey: key ?? english, value: english, table: nil)
        ?? english
      : english
    return formatted(format, arguments, language: language)
  }

  // Some import labels and stored history descriptions still carry German text.
  package static func legacyText(_ source: String, _ arguments: CVarArg...) -> String {
    let language = AppLanguage.current
    let format =
      language == .english
      ? englishBundle?.localizedString(forKey: source, value: source, table: "Legacy") ?? source
      : source
    return formatted(format, arguments, language: language)
  }

  private static func formatted(_ format: String, _ arguments: [CVarArg], language: AppLanguage) -> String {
    guard !arguments.isEmpty else { return format }
    return String(format: format, locale: language.locale, arguments: arguments)
  }
}
