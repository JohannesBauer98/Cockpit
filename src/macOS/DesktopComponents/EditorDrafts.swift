import DesignSystem
import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package struct EditorSession {
  package let document: DocumentStamp

  @MainActor package func commit(in model: FeatureModel, _ action: () -> Bool) -> Bool {
    guard model.databaseReady, document == DocumentStamp(model) else {
      model.error =
        L10n.text(
          "The portfolio has changed since this draft was opened. Close the draft and reopen the editor."
        )
      return false
    }
    return action()
  }

  package init(document: DocumentStamp) {
    self.document = document
  }
}

package func upsert<T: Identifiable>(_ item: T, in list: inout [T]) {
  if let index = list.firstIndex(where: { $0.id == item.id }) {
    list[index] = item
  } else {
    list.append(item)
  }
}
