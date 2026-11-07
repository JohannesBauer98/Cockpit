import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package struct CurrencyPair: Hashable, Sendable {
  package let base: String
  package let quote: String

  package var label: String { "\(base) / \(quote)" }

  package init(base: String, quote: String) {
    self.base = base
    self.quote = quote
  }
}
