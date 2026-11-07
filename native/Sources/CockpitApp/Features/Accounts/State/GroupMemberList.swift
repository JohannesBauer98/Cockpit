import DesignSystem
import Foundation
import PortfolioCore

package enum GroupMemberFilter: CaseIterable {
  case all, accounts, portfolios
}

package struct GroupMemberChoice: Identifiable {
  package let id: LedgerDetailTarget
  package let name: String
  package let currency: String?
  package let retired: Bool?
}

/// Search and type filters affect presentation only; the draft retains all selections and weights.
package func groupMemberChoices(
  in document: PortfolioDocument, visibility: AssetVisibility,
  retainingPortfolios: Set<String>, selected: Set<LedgerDetailTarget>,
  search: String, filter: GroupMemberFilter
) -> [GroupMemberChoice] {
  var rows: [GroupMemberChoice] = []
  if filter != .portfolios {
    rows += document.accounts.map {
      GroupMemberChoice(
        id: .account($0.id), name: $0.name, currency: $0.currency, retired: $0.retired)
    }
  }
  if filter != .accounts {
    rows += visibility.portfolios(in: document, retaining: retainingPortfolios).map {
      GroupMemberChoice(id: .portfolio($0.id), name: $0.name, currency: nil, retired: $0.retired)
    }
  }
  let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
  if !query.isEmpty {
    rows = rows.filter {
      $0.name.localizedStandardContains(query)
        || ($0.currency?.localizedStandardContains(query) ?? false)
    }
  }
  // Preserve source order within each section, including duplicate names and shared owner IDs.
  return rows.filter { selected.contains($0.id) } + rows.filter { !selected.contains($0.id) }
}
