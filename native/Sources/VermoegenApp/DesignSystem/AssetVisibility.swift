import AppContracts
import AppInterface
import PortfolioCore
import SwiftUI

/// Filters presentation only. Report inputs and persisted records remain complete.
package enum AssetVisibility: Hashable, Sendable {
  case active
  case all
  case inactive

  package func includes(retired: Bool?) -> Bool {
    switch self {
    case .active: retired != true
    case .all: true
    case .inactive: retired == true
    }
  }

  package func securities(in document: PortfolioDocument, retaining ids: Set<String> = [])
    -> [Security]
  {
    document.securities.filter { includes(retired: $0.retired) || ids.contains($0.id) }
  }

  package func accounts(in document: PortfolioDocument) -> [Account] {
    document.accounts.filter { includes(retired: $0.retired) }
  }

  package func portfolios(in document: PortfolioDocument, retaining ids: Set<String> = [])
    -> [Portfolio]
  {
    document.portfolios.filter { includes(retired: $0.retired) || ids.contains($0.id) }
  }

  package func visibleSecurityIDs(in document: PortfolioDocument) -> Set<String> {
    Set(securities(in: document).map(\.id))
  }

  package func visiblePortfolioIDs(in document: PortfolioDocument) -> Set<String> {
    Set(portfolios(in: document).map(\.id))
  }

  package func hiddenSecurityIDs(in document: PortfolioDocument) -> Set<String> {
    Set(document.securities.lazy.filter { !includes(retired: $0.retired) }.map(\.id))
  }

  package func hiddenPortfolioIDs(in document: PortfolioDocument) -> Set<String> {
    Set(document.portfolios.lazy.filter { !includes(retired: $0.retired) }.map(\.id))
  }

  package func visibleHoldings(_ holdings: [Holding], in document: PortfolioDocument) -> [Holding] {
    guard self != .all else { return holdings }
    let securities = hiddenSecurityIDs(in: document)
    let portfolios = hiddenPortfolioIDs(in: document)
    return holdings.filter { holding in
      !securities.contains(holding.securityId)
        && !(holding.portfolioId.map(portfolios.contains) ?? false)
    }
  }
}

package struct AssetVisibilityKey: EnvironmentKey {
  package static let defaultValue = AssetVisibility.active

  package init() {}
}

extension EnvironmentValues {
  package var assetVisibility: AssetVisibility {
    get { self[AssetVisibilityKey.self] }
    set { self[AssetVisibilityKey.self] = newValue }
  }
}

package func assetStatusLabel(_ name: String, retired: Bool?) -> String {
  retired == true ? L10n.text("%@ (inactive)", name) : name
}
