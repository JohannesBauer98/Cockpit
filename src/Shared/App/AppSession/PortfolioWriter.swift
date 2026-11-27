import Foundation
import PortfolioPersistence

/// The queue owns the connection and its row cache for one open portfolio.
/// Only values cross the queue boundary. The store never leaves the queue.
final class PortfolioWriter: @unchecked Sendable {
  private let queue = DispatchQueue(label: "Cockpit.PortfolioSave", qos: .userInitiated)
  private var connection: (location: PortfolioStoreLocation, store: PortfolioStore)?

  func write<Value: Sendable>(
    to location: PortfolioStoreLocation,
    _ operation: @escaping @Sendable (PortfolioStore) throws -> Value
  ) async throws -> Value {
    try await withCheckedThrowingContinuation { continuation in
      queue.async {
        continuation.resume(with: Result {
          try location.requireCurrentFile()
          if let connection = self.connection, connection.location == location {
            return try operation(connection.store)
          }
          let store = try PortfolioStore.openExisting(location.url)
          try location.requireCurrentFile()
          self.connection = (location, store)
          return try operation(store)
        })
      }
    }
  }

  func reset() {
    queue.async { self.connection = nil }
  }
}
