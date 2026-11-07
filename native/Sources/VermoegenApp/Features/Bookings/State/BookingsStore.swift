import AppContracts
import Combine
import Foundation
import PortfolioCore

@MainActor package final class BookingsStore: ObservableObject {
  package weak var model: (any DocumentEditing)?
  package init() {}
  private var databaseReady: Bool {
    model?.databaseReady ?? false
  }
  private var documentIdentity: UUID {
    model?.documentIdentity ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
  }
  private var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  private var revision: Int64 {
    model?.documentRevision ?? 0
  }
  @discardableResult package func updateDocument(
    _ description: String = "Änderung", statusMessage: String? = nil,
    _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool { model?.updateDocument(description, statusMessage: statusMessage, edit) ?? false }
  @discardableResult package func saveTransaction(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) -> Bool {
    updateDocument("Buchung gespeichert") {
      try LedgerCommands.upsert(
        transaction, in: &$0, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId,
        targetAmount: targetAmount)
    }
  }
  @discardableResult package func deleteTransaction(_ id: String) -> Bool {
    updateDocument("Buchung gelöscht") { LedgerCommands.deleteTransaction(id, in: &$0) }
  }
  @discardableResult package func deleteTransactions(
    _ ids: Set<String>, expectedIdentity: UUID, expectedRevision: Int64
  ) -> Bool {
    guard databaseReady, expectedIdentity == documentIdentity, expectedRevision == revision else {
      error = L10n.text(
        "The portfolio changed while you were making a selection. Please select the transactions again."
      )
      return false
    }
    return updateDocument("Ausgewählte Buchungen gelöscht") {
      try LedgerCommands.deleteTransactions(ids, in: &$0)
    }
  }
}
