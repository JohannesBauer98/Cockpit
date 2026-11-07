import AppContracts
import Foundation
import PortfolioCore

/// Immutable document input keeps this feature independently testable.
package struct {{TYPE}}State {
  package let stamp: DocumentStamp
  package let securityCount: Int
  @MainActor package init(document: any DocumentReading) {
    stamp = DocumentStamp(document)
    securityCount = document.document.securities.count
  }
}
