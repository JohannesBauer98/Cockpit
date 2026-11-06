import Foundation
import PortfolioCore

/// Store only IDs, so editing a group's membership immediately changes its reports.
enum ReportScopeSelection: Hashable, Sendable {
  case client
  case account(String)
  case portfolio(String)
  case group(String)

  func resolve(in document: PortfolioDocument) throws -> PortfolioReportScope {
    switch self {
    case .client: return .client
    case .account(let id): return .account(id)
    case .portfolio(let id): return .portfolio(id, includeReferenceAccount: true)
    case .group(let id):
      guard let group = document.portfolioGroups?.first(where: { $0.id == id }) else {
        throw PortfolioCalculationError.unsupported(
          L10n.text("Die ausgewählte Kontengruppe ist nicht mehr vorhanden."))
      }
      return .group(group)
    }
  }

  func prepare(in document: PortfolioDocument, options: OverviewOptions) throws
    -> PortfolioReportContext
  {
    try preparePortfolioReport(document, scope: resolve(in: document), options: options)
  }

  func exists(in document: PortfolioDocument) -> Bool {
    switch self {
    case .client: true
    case .account(let id): document.accounts.contains { $0.id == id }
    case .portfolio(let id): document.portfolios.contains { $0.id == id }
    case .group(let id): document.portfolioGroups?.contains { $0.id == id } == true
    }
  }

  func title(in document: PortfolioDocument) -> String {
    switch self {
    case .client: L10n.text("Gesamtes Portfolio")
    case .account(let id): document.accounts.first { $0.id == id }?.name ?? L10n.text("Fehlendes Konto")
    case .portfolio(let id): document.portfolios.first { $0.id == id }?.name ?? L10n.text("Fehlendes Depot")
    case .group(let id): document.portfolioGroups?.first { $0.id == id }?.name ?? L10n.text("Fehlende Gruppe")
    }
  }
}
