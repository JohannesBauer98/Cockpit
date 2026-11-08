import DesignSystem
import PortfolioCore

/// A presentation-only projection. Indices always refer to the complete category draft.
package struct TaxonomyAssignmentList {
  package struct Asset: Identifiable {
    package enum Kind { case security, account }
    package let id: String
    package let name: String
    package let kind: Kind
    package let retired: Bool?
  }

  package struct Entry: Identifiable {
    package var id: Int { index }
    package let index: Int
    package let assignment: ClassificationAssignment
    package let asset: Asset?
  }

  package let options: [Asset]
  package let entries: [Entry]
  package let totalCount: Int
  package let inactiveCount: Int
  package var hiddenCount: Int { totalCount - entries.count }

  package init(
    document: PortfolioDocument, assignments: [ClassificationAssignment],
    visibility: AssetVisibility = .active
  ) {
    let names = ledgerNames(document)
    let assets = document.securities.map {
      Asset(id: $0.id, name: names[$0.id] ?? $0.name, kind: .security, retired: $0.retired)
    } + document.accounts.map {
      Asset(id: $0.id, name: names[$0.id] ?? $0.name, kind: .account, retired: $0.retired)
    }
    let byID = Dictionary(assets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let assigned = Set(assignments.map(\.vehicleId))
    options = assets.filter { visibility.includes(retired: $0.retired) && !assigned.contains($0.id) }
      .sorted { $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name }
    entries = assignments.enumerated().compactMap { index, assignment in
      let asset = byID[assignment.vehicleId]
      // Unresolved references stay available for repair in every filter, without claiming a status.
      guard asset.map({ visibility.includes(retired: $0.retired) }) ?? true else { return nil }
      return Entry(index: index, assignment: assignment, asset: asset)
    }
    totalCount = assignments.count
    inactiveCount = assignments.filter { byID[$0.vehicleId]?.retired == true }.count
  }
}
