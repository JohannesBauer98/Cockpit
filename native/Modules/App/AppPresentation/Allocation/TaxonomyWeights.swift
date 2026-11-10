import AppContracts
import Foundation
import PortfolioCore

package struct TaxonomyWeights {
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
