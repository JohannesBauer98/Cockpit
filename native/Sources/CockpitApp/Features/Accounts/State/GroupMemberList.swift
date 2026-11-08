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

  package var isAccount: Bool {
    if case .account = id { return true }
    return false
  }
}

/// Search and type filters affect presentation only; the draft retains all selections and weights.
package func groupMemberChoices(
  in document: PortfolioDocument, showInactive: Bool = false,
  selected: Set<LedgerDetailTarget>,
  search: String, filter: GroupMemberFilter
) -> [GroupMemberChoice] {
  var rows: [GroupMemberChoice] = []
  if filter != .portfolios {
    rows += document.accounts.filter { showInactive || $0.retired != true }.map {
      GroupMemberChoice(
        id: .account($0.id), name: $0.name, currency: $0.currency, retired: $0.retired)
    }
  }
  if filter != .accounts {
    rows += document.portfolios.filter { showInactive || $0.retired != true }.map {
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
  return [true, false].flatMap { isAccount in
    let section = rows.filter { $0.isAccount == isAccount }
    return section.filter { selected.contains($0.id) } + section.filter { !selected.contains($0.id) }
  }
}
