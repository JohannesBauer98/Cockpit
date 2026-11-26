import Foundation
import PortfolioCore

@MainActor package protocol DocumentReading: AnyObject {
  var document: PortfolioDocument { get }
  var documentIdentity: UUID { get }
  var documentRevision: Int64 { get }
  var databaseReady: Bool { get }
}

@MainActor package protocol DocumentEditing: DocumentReading {
  var error: String? { get set }
  var status: String { get set }
  @discardableResult func saveDocument(
    _ updated: PortfolioDocument, description: String, statusMessage: String?
  ) -> Bool
  @discardableResult func updateDocument(
    _ description: String, statusMessage: String?, _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool
  @discardableResult func saveDocumentInBackground(
    _ updated: PortfolioDocument, description: String, statusMessage: String?, expected: DocumentStamp
  ) async -> Bool
}

package extension DocumentEditing {
  @discardableResult func saveDocumentInBackground(
    _ updated: PortfolioDocument, description: String, statusMessage: String?, expected: DocumentStamp
  ) async -> Bool {
    guard expected == DocumentStamp(self), !Task.isCancelled else { return false }
    return saveDocument(updated, description: description, statusMessage: statusMessage)
  }

  @discardableResult func updateDocumentInBackground(
    _ description: String, statusMessage: String? = nil,
    _ edit: @escaping @Sendable (inout PortfolioDocument) throws -> Void
  ) async -> Bool {
    let expected = DocumentStamp(self)
    let input = document
    do {
      let updated = try await Task.detached(priority: .userInitiated) {
        var updated = input
        try edit(&updated)
        return updated
      }.value
      return await saveDocumentInBackground(updated, description: description, statusMessage: statusMessage,
        expected: expected)
    } catch {
      if expected == DocumentStamp(self), !Task.isCancelled { self.error = error.localizedDescription }
      return false
    }
  }

  @discardableResult func saveEditorChangesInBackground(
    _ description: String, statusMessage: String? = nil,
    _ edit: (inout PortfolioDocument) throws -> Void
  ) async -> Bool {
    let expected = DocumentStamp(self)
    var updated = document
    do { try edit(&updated) }
    catch {
      self.error = error.localizedDescription
      return false
    }
    return await saveDocumentInBackground(updated, description: description, statusMessage: statusMessage,
      expected: expected)
  }
}

package enum PortfolioWritePhase: Sendable {
  case saving, publishing

  package var title: String { L10n.text("Updating portfolio") }

  package var detail: String {
    switch self {
    case .saving: L10n.text("Saving changes to the portfolio file…")
    case .publishing: L10n.text("Saving to linked file…")
    }
  }
}

package struct DocumentStamp: Equatable, Sendable {
  package let identity: UUID
  package let revision: Int64
  package init(identity: UUID, revision: Int64) {
    self.identity = identity
    self.revision = revision
  }
  @MainActor package init(_ document: any DocumentReading) {
    self.init(identity: document.documentIdentity, revision: document.documentRevision)
  }
}
