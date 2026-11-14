import DesignSystem
import AppContracts
import AppInterface
import PortfolioCore

package struct BookingImportLabels {
  package static let noPortfolio = L10n.text("No portfolio selected")
  private let accounts: [String: String]
  private let portfolios: [String: String]
  private let securities: [String: String]

  package init(_ document: PortfolioDocument, newSecurities: [Security] = []) {
    accounts = Self.uniqueLabels(
      document.accounts.map { ($0.id, "\($0.name) · \($0.currency)") })
    portfolios = Self.uniqueLabels(
      document.portfolios.map { ($0.id, $0.name) }, reserved: [Self.noPortfolio])
    securities = Dictionary(
      (document.securities + newSecurities).map { ($0.id, $0.name) },
      uniquingKeysWith: { existing, _ in existing })
  }

  package func account(_ id: String) -> String { accounts[id] ?? "—" }
  package func portfolio(_ id: String) -> String { portfolios[id] ?? "—" }
  package func security(_ id: String?) -> String { id.flatMap { securities[$0] } ?? "—" }

  package func owner(_ transaction: Transaction) -> String {
    switch transaction.ownerType {
    case "account": return accounts[transaction.ownerId].map { L10n.text("Account · ") + $0 } ?? "—"
    case "portfolio":
      return portfolios[transaction.ownerId].map { L10n.text("Portfolio · ") + $0 } ?? "—"
    default: return "—"
    }
  }

  private static func uniqueLabels(
    _ targets: [(id: String, label: String)], reserved: Set<String> = []
  ) -> [String: String] {
    let groups = Dictionary(grouping: targets, by: \.label)
    var used = Set(groups.keys).union(reserved)
    var result: [String: String] = [:]
    for target in targets.sorted(by: { $0.id < $1.id }) {
      guard groups[target.label, default: []].count > 1 || reserved.contains(target.label) else {
        result[target.id] = target.label
        continue
      }
      var length = min(6, target.id.count)
      var label = "\(target.label) · ID \(target.id.suffix(length))"
      while used.contains(label), length < target.id.count {
        length += 1
        label = "\(target.label) · ID \(target.id.suffix(length))"
      }
      let candidate = label
      var ordinal = 2
      while !used.insert(label).inserted {
        label = "\(candidate) (\(ordinal))"
        ordinal += 1
      }
      result[target.id] = label
    }
    return result
  }
}
