import Foundation

/// A captured database operation. AppShell validates its document stamp after the save panel.
@MainActor package struct DatabaseBackupRequest {
  private let operation: (URL) throws -> Void
  private let backgroundOperation: ((URL) async throws -> Void)?
  package init(
    _ operation: @escaping (URL) throws -> Void,
    inBackground backgroundOperation: ((URL) async throws -> Void)? = nil
  ) {
    self.operation = operation
    self.backgroundOperation = backgroundOperation
  }
  package func write(to url: URL) throws { try operation(url) }
  package func writeInBackground(to url: URL) async throws {
    if let backgroundOperation { try await backgroundOperation(url) }
    else { try write(to: url) }
  }
}
