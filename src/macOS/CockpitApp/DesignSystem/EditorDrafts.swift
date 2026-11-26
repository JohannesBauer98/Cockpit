import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package struct EditorSession {
  package let document: DocumentStamp

  @MainActor package func commit(in model: FeatureModel, _ action: () -> Bool) -> Bool {
    guard isCurrent(in: model) else { return false }
    return action()
  }

  @MainActor package func isCurrent(in model: FeatureModel) -> Bool {
    guard model.databaseReady, document == DocumentStamp(model) else {
      model.error =
        L10n.text(
          "The portfolio has changed since this draft was opened. Close the draft and reopen the editor."
        )
      return false
    }
    return true
  }

  package init(document: DocumentStamp) {
    self.document = document
  }
}

package enum FirstBookingAction: Equatable {
  case addAccount
  case recordDeposit

  package init?(_ document: PortfolioDocument) {
    guard document.transactions.isEmpty else { return nil }
    self = document.accounts.contains { $0.retired != true } ? .recordDeposit : .addAccount
  }
}

package func upsert<T: Identifiable>(_ item: T, in list: inout [T]) {
  if let index = list.firstIndex(where: { $0.id == item.id }) {
    list[index] = item
  } else {
    list.append(item)
  }
}
