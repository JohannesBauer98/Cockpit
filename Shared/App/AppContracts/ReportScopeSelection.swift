import Foundation
import PortfolioCore

/// Store only IDs, so editing a group's membership immediately changes its reports.
package enum ReportScopeSelection: Hashable, Sendable {
  case client
  case account(String)
  case portfolio(String)
  case group(String)

  package func resolve(in document: PortfolioDocument) throws -> PortfolioReportScope {
    switch self {
    case .client: return .client
    case .account(let id): return .account(id)
    case .portfolio(let id): return .portfolio(id, includeReferenceAccount: true)
    case .group(let id):
      guard let group = document.portfolioGroups?.first(where: { $0.id == id }) else {
        throw PortfolioCalculationError.unsupported(
          L10n.text("The selected account group no longer exists."))
      }
      return .group(group)
    }
  }

  package func prepare(in document: PortfolioDocument, options: OverviewOptions) throws
    -> PortfolioReportContext
  {
    try preparePortfolioReport(document, scope: resolve(in: document), options: options)
  }

  package func exists(in document: PortfolioDocument) -> Bool {
    switch self {
    case .client: true
    case .account(let id): document.accounts.contains { $0.id == id }
    case .portfolio(let id): document.portfolios.contains { $0.id == id }
    case .group(let id): document.portfolioGroups?.contains { $0.id == id } == true
    }
  }

  package func title(in document: PortfolioDocument) -> String {
    switch self {
    case .client: L10n.text("Entire Portfolio")
    case .account(let id):
      document.accounts.first { $0.id == id }?.name ?? L10n.text("Missing Account")
    case .portfolio(let id):
      document.portfolios.first { $0.id == id }?.name ?? L10n.text("Missing Portfolio")
    case .group(let id):
      document.portfolioGroups?.first { $0.id == id }?.name ?? L10n.text("Missing Group")
    }
  }
}
