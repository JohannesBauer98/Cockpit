import DesignSystem
import Foundation
import PortfolioCore

package struct SecurityFilter {
  package var search: String
  package var visibility: AssetVisibility
  package var members: Set<String>?
  package init(search: String, visibility: AssetVisibility, members: Set<String>?) {
    self.search = search
    self.visibility = visibility
    self.members = members
  }
  package func includes(_ security: Security) -> Bool {
    let match =
      search.isEmpty
      || [security.name, security.isin, security.wkn, security.ticker]
        .compactMap { $0 }.contains { $0.localizedStandardContains(search) }
    return match && visibility.includes(retired: security.retired)
      && (members?.contains(security.id) ?? true)
  }
}
