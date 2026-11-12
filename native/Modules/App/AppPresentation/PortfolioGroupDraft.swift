import AppContracts
import PortfolioCore
import PortfolioIO

package func savePortfolioGroup(
  in document: inout PortfolioDocument, original: PortfolioGroup?, id: String,
  name: String, accounts: Set<String>, portfolios: Set<String>, weights: GroupWeightDraft
) throws {
  let name = try WorkbenchFormat.validatedName(name)
  guard !accounts.isEmpty || !portfolios.isEmpty else {
    throw ViewInputError(L10n.text("Select at least one account or portfolio."))
  }
  let currentAccounts = document.accounts.filter { accounts.contains($0.id) }.map(\.id)
  let currentPortfolios = document.portfolios.filter { portfolios.contains($0.id) }.map(\.id)
  guard currentAccounts.count == accounts.count, currentPortfolios.count == portfolios.count
  else {
    throw ViewInputError(
      L10n.text("At least one selected account or portfolio is missing."))
  }
  var groups = document.portfolioGroups ?? []
  if let original, !groups.contains(original) {
    throw ViewInputError(L10n.text("This account group has changed."))
  }
  var row = original ?? PortfolioGroup(id: id, name: name, portfolioIds: [], accountIds: [])
  row.name = name
  if Set(row.portfolioIds) != portfolios { row.portfolioIds = currentPortfolios }
  if Set(row.accountIds) != accounts { row.accountIds = currentAccounts }
  try weights.apply(to: &row, in: document)
  if let index = groups.firstIndex(where: { $0.id == id }) {
    groups[index] = row
  } else {
    groups.append(row)
  }
  document.portfolioGroups = groups
}

package func removePortfolioGroup(_ original: PortfolioGroup, from document: inout PortfolioDocument) throws {
  guard var groups = document.portfolioGroups,
    let index = groups.firstIndex(of: original)
  else {
    throw ViewInputError(L10n.text("This account group has changed."))
  }
  try validatePortfolioGroupRemoval(original.id, from: document)
  groups.remove(at: index)
  document.portfolioGroups = groups
}
