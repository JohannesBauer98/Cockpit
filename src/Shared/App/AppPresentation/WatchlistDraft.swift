import AppContracts
import Foundation
import PortfolioCore

package struct WatchlistMembership {
  package let byList: [String: [Security]]
  package let all: [Security]
  package let hasAssignments: Bool

  package init(lists: [Watchlist], securities: [Security]) {
    let securitiesByID = Dictionary(
      securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var byList: [String: [Security]] = [:]
    var all: [Security] = []
    var allIDs: Set<String> = []
    for list in lists {
      var listIDs: Set<String> = []
      let members = list.securityIds.compactMap { id in
        listIDs.insert(id).inserted ? securitiesByID[id] : nil
      }
      byList[list.id] = members
      all.append(contentsOf: members.filter { allIDs.insert($0.id).inserted })
    }
    self.byList = byList
    self.all = all
    hasAssignments = lists.contains { !$0.securityIds.isEmpty }
  }
}

package struct WatchlistChoices {
  package let rows: [Security]
  package let selectedCount: Int
  package let hiddenCount: Int
  package let emptyTitle: String?

  package var title: String {
    hiddenCount == 0
      ? L10n.text("%@ selected", String(selectedCount))
      : L10n.text("%@ selected · %@ hidden", String(selectedCount), String(hiddenCount))
  }

  package var retentionNote: String? {
    hiddenCount > 0
      ? L10n.text("Inactive or unavailable securities stay on the watchlist when you save.")
      : nil
  }

  package init(
    in document: PortfolioDocument, original: Watchlist?, members: Set<String>,
    visibility: AssetVisibility, query: String
  ) {
    let visible = visibility.securities(in: document)
    // Keep rows in place while toggling. Search only changes which rows are shown.
    let initial = Set(original?.securityIds ?? [])
    let search = WorkbenchFormat.trimmed(query)
    var visibleIDs = Set<String>()
    var existing: [Security] = []
    var others: [Security] = []
    for row in visible {
      guard visibleIDs.insert(row.id).inserted else { continue }
      guard search.isEmpty || [row.name, row.isin, row.ticker, row.wkn].compactMap({ $0 })
        .contains(where: { $0.localizedStandardContains(search) }) else { continue }
      if initial.contains(row.id) { existing.append(row) } else { others.append(row) }
    }
    selectedCount = members.intersection(visibleIDs).count
    hiddenCount = members.count - selectedCount
    rows = existing + others
    emptyTitle = rows.isEmpty
      ? (search.isEmpty ? L10n.text("No visible securities.") : L10n.text("No matching securities"))
      : nil
  }
}

package func saveWatchlist(
  original: Watchlist?, name: String, members: Set<String>, in document: inout PortfolioDocument
) throws {
  let name = try WorkbenchFormat.validatedName(name)
  let retained = (original?.securityIds ?? []).filter(members.contains)
  var remaining = members.subtracting(retained)
  let added = document.securities.compactMap { remaining.remove($0.id) }
  if let original {
    guard let index = document.watchlists.firstIndex(of: original) else {
      throw ViewInputError(L10n.text("The portfolio has changed since this draft was opened. Close the draft and reopen the editor."))
    }
    document.watchlists[index].name = name
    document.watchlists[index].securityIds = retained + added
  } else {
    document.watchlists.append(Watchlist(id: UUID().uuidString, name: name, securityIds: added))
  }
}

package func watchlistIdentifier(_ item: Security) -> String? {
  [item.ticker, item.isin, item.wkn].compactMap { $0 }.first { !$0.isEmpty }
}
