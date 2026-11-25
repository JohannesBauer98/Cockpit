import AppContracts
import PortfolioCore
import SwiftUI

package struct TaxonomyCategoryMoveActions: View {
  let root: Classification
  let categoryID: String
  let move: (TaxonomyCategoryPlacement) -> Void

  package var body: some View {
    if let parent = taxonomyCategoryParent(root, id: categoryID),
      let index = parent.children.firstIndex(where: { $0.id == categoryID }) {
      if index > 0 {
        Button(L10n.text("Move Up")) { move(.before(parent.children[index - 1].id)) }
      }
      if index + 1 < parent.children.count {
        Button(L10n.text("Move Down")) { move(.after(parent.children[index + 1].id)) }
      }
      let excluded = Set(taxonomyNodes(parent.children[index]).map { $0.0.id }).union([parent.id])
      let destinations = taxonomyNodes(root).filter { !excluded.contains($0.0.id) }
      Menu(L10n.text("Move into Category")) {
        ForEach(destinations, id: \.0.id) { node, depth in
          Button(String(repeating: "› ", count: min(depth, 5)) + node.name) { move(.inside(node.id)) }
        }
      }.disabled(destinations.isEmpty)
    }
  }

  package init(root: Classification, categoryID: String, move: @escaping (TaxonomyCategoryPlacement) -> Void) {
    self.root = root
    self.categoryID = categoryID
    self.move = move
  }
}
