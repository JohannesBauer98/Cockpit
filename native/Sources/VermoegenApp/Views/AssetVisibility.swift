import PortfolioCore
import SwiftUI

/// Filters presentation only. Report inputs and persisted records remain complete.
enum AssetVisibility: Hashable, Sendable {
  case active
  case all
  case inactive

  func includes(retired: Bool?) -> Bool {
    switch self {
    case .active: retired != true
    case .all: true
    case .inactive: retired == true
    }
  }

  func securities(in document: PortfolioDocument, retaining ids: Set<String> = []) -> [Security] {
    document.securities.filter { includes(retired: $0.retired) || ids.contains($0.id) }
  }

  func accounts(in document: PortfolioDocument) -> [Account] {
    document.accounts.filter { includes(retired: $0.retired) }
  }

  func portfolios(in document: PortfolioDocument, retaining ids: Set<String> = []) -> [Portfolio] {
    document.portfolios.filter { includes(retired: $0.retired) || ids.contains($0.id) }
  }

  func visibleSecurityIDs(in document: PortfolioDocument) -> Set<String> {
    Set(securities(in: document).map(\.id))
  }

  func visiblePortfolioIDs(in document: PortfolioDocument) -> Set<String> {
    Set(portfolios(in: document).map(\.id))
  }

  func hiddenSecurityIDs(in document: PortfolioDocument) -> Set<String> {
    Set(document.securities.lazy.filter { !includes(retired: $0.retired) }.map(\.id))
  }

  func hiddenPortfolioIDs(in document: PortfolioDocument) -> Set<String> {
    Set(document.portfolios.lazy.filter { !includes(retired: $0.retired) }.map(\.id))
  }

  func visibleHoldings(_ holdings: [Holding], in document: PortfolioDocument) -> [Holding] {
    guard self != .all else { return holdings }
    let securities = hiddenSecurityIDs(in: document)
    let portfolios = hiddenPortfolioIDs(in: document)
    return holdings.filter { holding in
      !securities.contains(holding.securityId)
        && !(holding.portfolioId.map(portfolios.contains) ?? false)
    }
  }
}

private struct AssetVisibilityKey: EnvironmentKey {
  static let defaultValue = AssetVisibility.active
}

private struct AssetVisibilitySelectionKey: EnvironmentKey {
  static var defaultValue: Binding<AssetVisibility> { .constant(.active) }
}

extension EnvironmentValues {
  var assetVisibility: AssetVisibility {
    get { self[AssetVisibilityKey.self] }
    set { self[AssetVisibilityKey.self] = newValue }
  }

  var assetVisibilitySelection: Binding<AssetVisibility> {
    get { self[AssetVisibilitySelectionKey.self] }
    set { self[AssetVisibilitySelectionKey.self] = newValue }
  }
}

struct AssetVisibilityToggle: View {
  @Environment(\.assetVisibilitySelection) private var selection

  var body: some View {
    Toggle("Inaktive anzeigen", isOn: selection.showsInactiveAssets)
      .help("Inaktive Wertpapiere und Depots einblenden")
  }
}

extension AssetVisibility {
  var showsInactiveAssets: Bool {
    get { self == .all }
    set { self = newValue ? .all : .active }
  }
}

func assetStatusLabel(_ name: String, retired: Bool?) -> String {
  retired == true ? "\(name) (inaktiv)" : name
}
