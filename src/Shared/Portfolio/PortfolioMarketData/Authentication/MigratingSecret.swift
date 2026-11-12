import Foundation

/// Retain access to credentials saved before the app was renamed.
@MainActor package final class MigratingSecret: PPTokenStorage {
  private let current: any PPTokenStorage
  private let legacy: any PPTokenStorage

  package init(current: any PPTokenStorage, legacy: any PPTokenStorage) {
    self.current = current
    self.legacy = legacy
  }

  package func contains() -> Bool { current.contains() || legacy.contains() }
  package func read() throws -> String? { try current.read() ?? legacy.read() }
  package func write(_ token: String) throws {
    try current.write(token)
    try legacy.delete()
  }
  package func delete() throws {
    // A failed deletion must not expose the old credentials again.
    try legacy.delete()
    try current.delete()
  }
}

@MainActor func appKeychainSecret(service: String, account: String) -> MigratingSecret {
  MigratingSecret(
    current: KeychainSecret(service: "de.johannes.cockpit." + service, account: account),
    legacy: KeychainSecret(service: "de.johannes.vermoegen." + service, account: account))
}
