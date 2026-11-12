import PortfolioCore

package func ledgerNames(_ document: PortfolioDocument) -> [String: String] {
  Dictionary(
    document.securities.map { ($0.id, $0.name) } + document.accounts.map { ($0.id, $0.name) }
      + document.portfolios.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
}
