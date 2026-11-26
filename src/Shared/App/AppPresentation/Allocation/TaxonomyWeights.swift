import AppContracts
import Foundation
import PortfolioCore

package struct TaxonomyWeights: Sendable {
  package var drafts: [String: String]

  package init(drafts: [String: String] = [:]) { self.drafts = drafts }

  package static func key(category: String, vehicle: String? = nil) -> String {
    vehicle.map { "\(category)/\($0)" } ?? category
  }

  package func text(_ raw: String?, category: String, vehicle: String? = nil) -> String {
    let raw = raw ?? "10000"
    return drafts[Self.key(category: category, vehicle: vehicle)]
      ?? WorkbenchFormat.decimal(raw).map { NSDecimalNumber(decimal: $0 / 100).stringValue } ?? raw
  }

  package func resolvedWeight(_ old: String?, category: String, vehicle: String? = nil) throws
    -> String?
  {
    guard let input = drafts[Self.key(category: category, vehicle: vehicle)] else { return old }
    let value = WorkbenchFormat.trimmed(input).replacingOccurrences(of: ",", with: ".")
    guard value.range(of: #"^\d{1,3}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
      let decimal = WorkbenchFormat.decimal(value), decimal <= 100
    else {
      throw ViewInputError(
        L10n.text(
          "Weights must be between 0 and 100% and have at most two decimal places."
        )
      )
    }
    return NSDecimalNumber(decimal: decimal * 100).stringValue
  }

  package func normalized(_ node: Classification) throws -> Classification {
    var node = node
    node.name = try WorkbenchFormat.validatedName(node.name, label: L10n.text("Category Name"))
    node.weight = try resolvedWeight(node.weight, category: node.id)
    node.assignments = try node.assignments.map { assignment in
      var assignment = assignment
      assignment.weight =
        try resolvedWeight(assignment.weight, category: node.id, vehicle: assignment.vehicleId)
        ?? assignment.weight
      return assignment
    }
    node.children = try node.children.map(normalized)
    return node
  }

  package func availableWeight(for vehicle: String, in root: Classification) -> String {
    let taken = taxonomyNodes((try? normalized(root)) ?? root)
      .flatMap { $0.0.assignments }.filter { $0.vehicleId == vehicle }
      .reduce(Decimal.zero) { $0 + (WorkbenchFormat.decimal($1.weight) ?? 0) }
    return NSDecimalNumber(decimal: max(0, 10000 - taken)).stringValue
  }

  package func validatedTaxonomy(id: String, name: String, root: Classification) throws -> Taxonomy {
    let name = try WorkbenchFormat.validatedName(name)
    let root = try normalized(root)
    var totals: [String: Decimal] = [:]
    for (node, _) in taxonomyNodes(root) {
      for assignment in node.assignments {
        totals[assignment.vehicleId, default: 0] += WorkbenchFormat.decimal(assignment.weight) ?? 0
      }
    }
    guard totals.values.allSatisfy({ $0 <= 10000 }) else {
      throw ViewInputError(L10n.text("Total assignments for an asset cannot exceed 100%."))
    }
    return Taxonomy(id: id, name: name, root: root)
  }
}

package func taxonomyNodes(_ node: Classification, depth: Int = 0) -> [(Classification, Int)] {
  [(node, depth)] + node.children.flatMap { taxonomyNodes($0, depth: depth + 1) }
}

package func updateTaxonomyCategory(_ node: inout Classification, id: String,
                                    _ action: (inout Classification) -> Void) {
  if node.id == id {
    action(&node)
    return
  }
  for index in node.children.indices { updateTaxonomyCategory(&node.children[index], id: id, action) }
}

package func removeTaxonomyCategory(_ node: inout Classification, id: String) {
  node.children.removeAll { $0.id == id }
  for index in node.children.indices { removeTaxonomyCategory(&node.children[index], id: id) }
}

package func addTaxonomyCategory(to root: inout Classification, under parent: String) -> String {
  let name = L10n.text(parent == root.id ? "New Main Category" : "New Subgroup")
  let child = Classification(id: UUID().uuidString, name: name, weight: "0")
  updateTaxonomyCategory(&root, id: parent) { $0.children.append(child) }
  return child.id
}

package func canUseRootAsMainTaxonomyCategory(_ root: Classification) -> Bool {
  root.children.isEmpty && !root.assignments.isEmpty
}

package func useRootAsMainTaxonomyCategory(_ root: inout Classification, drafts: inout [String: String]) {
  guard canUseRootAsMainTaxonomyCategory(root) else { return }
  var category = root
  // The old root's weight was implicit. Keep its existing share on the new level.
  category.weight = "10000"
  drafts.removeValue(forKey: TaxonomyWeights.key(category: category.id))
  root = Classification(id: UUID().uuidString, name: L10n.text("Entire Portfolio"), weight: "10000",
    children: [category])
}

package enum TaxonomyCategoryPlacement: Equatable, Sendable {
  case before(String), after(String), inside(String)

  private var targetID: String {
    switch self {
    case .before(let id), .after(let id), .inside(let id): id
    }
  }

  private func parentID(in root: Classification) -> String? {
    switch self {
    case .inside(let id): taxonomyCategory(root, id: id)?.id
    case .before(let id), .after(let id): taxonomyCategoryParent(root, id: id)?.id
    }
  }

  package func canMove(_ id: String, in root: Classification) -> Bool {
    guard id != root.id, let source = taxonomyCategory(root, id: id),
      parentID(in: root) != nil else { return false }
    return taxonomyCategory(source, id: targetID) == nil
  }

  @discardableResult package func move(_ id: String, in root: inout Classification) -> Bool {
    guard canMove(id, in: root), let source = taxonomyCategory(root, id: id),
      let parent = parentID(in: root) else { return false }
    var updated = root
    removeTaxonomyCategory(&updated, id: id)
    // Resolve relative to the target after removal so moving down among siblings
    // cannot shift the insertion point by one.
    updateTaxonomyCategory(&updated, id: parent) { node in
      switch self {
      case .inside: node.children.append(source)
      case .before(let anchor), .after(let anchor):
        guard let index = node.children.firstIndex(where: { $0.id == anchor }) else { return }
        node.children.insert(source, at: self == .after(anchor) ? index + 1 : index)
      }
    }
    guard updated != root else { return false }
    root = updated
    return true
  }
}

private func taxonomyCategory(_ node: Classification, id: String) -> Classification? {
  if node.id == id { return node }
  for child in node.children {
    if let match = taxonomyCategory(child, id: id) { return match }
  }
  return nil
}

package func taxonomyCategoryParent(_ node: Classification, id: String) -> Classification? {
  if node.children.contains(where: { $0.id == id }) { return node }
  for child in node.children {
    if let parent = taxonomyCategoryParent(child, id: id) { return parent }
  }
  return nil
}

package extension DocumentEditing {
  func updateTaxonomyInBackground(
    project: UUID, original: Taxonomy?, description: String,
    _ update: @escaping @Sendable (inout [Taxonomy]) throws -> Void
  ) async -> Bool {
    let conflict = L10n.text("This classification has changed. Reopen the editor to use the latest version.")
    guard databaseReady, documentIdentity == project else { error = conflict; return false }
    return await updateDocumentInBackground(description) { document in
      if let original, !document.taxonomies.contains(original) { throw ViewInputError(conflict) }
      try update(&document.taxonomies)
    }
  }
}
