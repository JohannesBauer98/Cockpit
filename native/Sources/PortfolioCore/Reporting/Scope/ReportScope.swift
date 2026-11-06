import Foundation

/// A single common filter for reports. Group weights are applied to individual
/// transactions before any valuation or return calculation.
public enum PortfolioReportScope: Sendable, Equatable {
  case client
  case account(String)
  case portfolio(String, includeReferenceAccount: Bool)
  case group(PortfolioGroup)
}

/// A prepared report context can be reused by overview, performance,
/// attribution, payments, benchmarks and dashboard calculations.
public struct PortfolioReportContext: Sendable {
  public let document: PortfolioDocument
  public let options: OverviewOptions
  let visibleAccountIds: Set<String>?
}

public func preparePortfolioReport(
  _ document: PortfolioDocument, scope: PortfolioReportScope, options: OverviewOptions
) throws -> PortfolioReportContext {
  guard options.accountId == nil, options.portfolioId == nil else {
    throw PortfolioCalculationError.unsupported(
      "Ein Berichtsbereich kann nicht mit einem weiteren Konten- oder Depotfilter kombiniert werden."
    )
  }
  var adjusted = options
  switch scope {
  case .client:
    return PortfolioReportContext(document: document, options: adjusted, visibleAccountIds: nil)
  case .account(let id):
    guard document.accounts.contains(where: { $0.id == id }) else {
      throw PortfolioCalculationError.unsupported("Konto des Berichtsbereichs fehlt.")
    }
    adjusted.accountId = id
    return PortfolioReportContext(document: document, options: adjusted, visibleAccountIds: nil)
  case .portfolio(let id, let includeReferenceAccount):
    guard document.portfolios.contains(where: { $0.id == id }) else {
      throw PortfolioCalculationError.unsupported("Depot des Berichtsbereichs fehlt.")
    }
    adjusted.portfolioId = id
    adjusted.includeReferenceAccount = includeReferenceAccount
    return PortfolioReportContext(document: document, options: adjusted, visibleAccountIds: nil)
  case .group(let group):
    let filtered = try filteredPortfolioGroup(document, group: group)
    return PortfolioReportContext(
      document: filtered, options: adjusted, visibleAccountIds: Set(group.accountIds))
  }
}

/// Synthetic balancing accounts in a group remain available to calculations,
/// but are not exposed as user-selected accounts in the overview.
public func calculateScopedOverview(_ context: PortfolioReportContext) throws -> Overview {
  var overview = try calculateOverview(context.document, options: context.options)
  if let visible = context.visibleAccountIds {
    overview.balances.removeAll { !visible.contains($0.accountId) }
  }
  return overview
}

/// Materializes a report scope for consumers, such as dashboards, that derive
/// several independent data series from the document. Explicit series outside
/// the selected accounts or portfolios are therefore unavailable. Securities
/// and their prices remain present so they can still serve as benchmarks.
/// The returned document is calculation-only and must not be saved or exported.
public func materializePortfolioReport(
  _ document: PortfolioDocument, scope: PortfolioReportScope
) throws -> PortfolioDocument {
  switch scope {
  case .client:
    return document
  case .account(let id):
    let group = PortfolioGroup(id: "scope", name: "scope", portfolioIds: [], accountIds: [id])
    return try filteredPortfolioGroup(document, group: group)
  case .portfolio(let id, let includeReferenceAccount):
    guard let portfolio = document.portfolios.first(where: { $0.id == id }) else {
      throw PortfolioCalculationError.unsupported("Depot des Berichtsbereichs fehlt.")
    }
    let accounts = includeReferenceAccount ? portfolio.referenceAccountId.map { [$0] } ?? [] : []
    let group = PortfolioGroup(id: "scope", name: "scope", portfolioIds: [id], accountIds: accounts)
    return try filteredPortfolioGroup(document, group: group)
  case .group(let group):
    return try filteredPortfolioGroup(document, group: group)
  }
}

/// Membership tests use the selected scope, not synthetic balancing accounts
/// that can appear in the materialized calculation document.
public func reportScopeContainsAccount(
  _ id: String, document: PortfolioDocument, scope: PortfolioReportScope
) -> Bool {
  guard document.accounts.contains(where: { $0.id == id }) else { return false }
  switch scope {
  case .client: return true
  case .account(let selected): return selected == id
  case .portfolio(let selected, let includeReferenceAccount):
    return includeReferenceAccount
      && document.portfolios.first(where: { $0.id == selected })?.referenceAccountId == id
  case .group(let group): return group.accountIds.contains(id)
  }
}

public func reportScopeContainsPortfolio(
  _ id: String, document: PortfolioDocument, scope: PortfolioReportScope
) -> Bool {
  guard document.portfolios.contains(where: { $0.id == id }) else { return false }
  switch scope {
  case .client: return true
  case .account: return false
  case .portfolio(let selected, _): return selected == id
  case .group(let group): return group.portfolioIds.contains(id)
  }
}
