import AppContracts
import PortfolioCore

package func removeSecurity(_ id: String, from document: inout PortfolioDocument) throws {
  guard !document.transactions.contains(where: { $0.securityId == id }),
    !document.plans.contains(where: { $0.securityId == id })
  else {
    throw ViewInputError(L10n.text("Transactions or investment plans use this security."))
  }
  document.securities.removeAll { $0.id == id }
  for i in document.watchlists.indices {
    document.watchlists[i].securityIds.removeAll { $0 == id }
  }
  for i in document.taxonomies.indices {
    removeAssignments(id, in: &document.taxonomies[i].root)
  }
}
