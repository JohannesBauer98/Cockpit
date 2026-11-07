import AppContracts
import AppInterface
import PortfolioCore

package func selectedSecurities(_ ids: Set<String>, visible: [Security]) -> [Security] {
  visible.filter { ids.contains($0.id) }
}

@discardableResult
package func changeSecurityStatus(
  _ ids: Set<String>, retired: Bool, in document: inout PortfolioDocument
) throws -> Int {
  try validateSecuritySelection(ids, document: document)
  var changed = 0
  for index in document.securities.indices where ids.contains(document.securities[index].id) {
    guard (document.securities[index].retired == true) != retired else { continue }
    document.securities[index].retired = retired
    changed += 1
  }
  return changed
}

@discardableResult
package func changeWatchlistMembership(
  _ ids: Set<String>, watchlistId: String, adding: Bool, in document: inout PortfolioDocument
) throws -> Int {
  try validateSecuritySelection(ids, document: document)
  guard let index = document.watchlists.firstIndex(where: { $0.id == watchlistId }) else {
    throw ViewInputError(L10n.text("This watchlist has been removed."))
  }
  let previous = document.watchlists[index].securityIds
  if adding {
    let newIds = ids.subtracting(previous)
    let added = document.securities.map(\.id).filter { newIds.contains($0) }
    document.watchlists[index].securityIds.append(contentsOf: added)
    return added.count
  }
  let remaining = previous.filter { !ids.contains($0) }
  document.watchlists[index].securityIds = remaining
  return previous.count - remaining.count
}

package func validateSecuritySelection(
  _ ids: Set<String>, document: PortfolioDocument
) throws {
  guard ids.isSubset(of: Set(document.securities.map(\.id))) else {
    throw ViewInputError(L10n.text("The selection includes securities that have been removed."))
  }
}
