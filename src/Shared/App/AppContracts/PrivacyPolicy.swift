import Foundation

package enum PrivacyPolicy {
  package static var url: URL {
    switch AppLanguage.current {
    case .german: URL(string: "https://cockpit-portfolio.johannes-bauer.dev/app-datenschutz")!
    case .english: URL(string: "https://cockpit-portfolio.johannes-bauer.dev/en/app-privacy")!
    }
  }
}
