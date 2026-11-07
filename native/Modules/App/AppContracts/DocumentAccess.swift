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
