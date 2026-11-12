import Foundation

/// A captured database operation. AppShell validates its document stamp after the save panel.
@MainActor package struct DatabaseBackupRequest {
  private let operation: (URL) throws -> Void
  package init(_ operation: @escaping (URL) throws -> Void) { self.operation = operation }
  package func write(to url: URL) throws { try operation(url) }
}
