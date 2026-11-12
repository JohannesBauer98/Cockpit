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

package func watchlistCandidates(
  in document: PortfolioDocument, visibility: AssetVisibility, query: String
) -> [Security] {
  let search = WorkbenchFormat.trimmed(query)
  return visibility.securities(in: document).filter { row in
    search.isEmpty || [row.name, row.isin, row.ticker, row.wkn].compactMap { $0 }
      .contains { $0.localizedStandardContains(search) }
  }
}

package func saveWatchlist(
  original: Watchlist?, name: String, members: Set<String>, in document: inout PortfolioDocument
) throws {
  let name = try WorkbenchFormat.validatedName(name)
  let retained = (original?.securityIds ?? []).filter(members.contains)
  let existing = Set(retained)
  let added = document.securities.map(\.id).filter { members.contains($0) && !existing.contains($0) }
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
