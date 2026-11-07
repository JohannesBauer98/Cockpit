@testable import CockpitApp
import Foundation
import PortfolioMarketData

@MainActor private final class MemorySecret: PPTokenStorage {
  var token: String?
  var rejectsWrites = false
  var rejectsDeletes = false
  init(_ token: String? = nil) { self.token = token }
  func contains() -> Bool { token != nil }
  func read() throws -> String? { token }
  func write(_ token: String) throws {
    if rejectsWrites { throw CheckFailure(description: "Write rejected") }
    self.token = token
  }
  func delete() throws {
    if rejectsDeletes { throw CheckFailure(description: "Delete rejected") }
    token = nil
  }
}

struct AppIdentityChecksScenario: ViewCheckSuite {
  static let name = "session.appidentity"
  @MainActor static func run() throws {
    let id = "cockpit-identity-" + UUID().uuidString
    let legacyDomain = id + ".previous"
    let currentDomain = id + ".current"
    let defaults = UserDefaults(suiteName: currentDomain)!
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(id)
    defer {
      defaults.removePersistentDomain(forName: legacyDomain)
      defaults.removePersistentDomain(forName: currentDomain)
      try? FileManager.default.removeItem(at: root)
    }
    defaults.setPersistentDomain([
      "interfaceLanguage": "de", "hidesFinancialValues": true,
      "lastDatabasePath": "/existing/portfolio.sqlite", "costMethod": "fifo",
      "recentPortfolios": Data("saved-catalog".utf8),
    ], forName: legacyDomain)
    defaults.setPersistentDomain(["costMethod": "movingAverage"], forName: currentDomain)
    AppIdentity.migratePreferences(in: defaults, from: legacyDomain, to: currentDomain)
    try require(defaults.string(forKey: "interfaceLanguage") == "de"
      && defaults.bool(forKey: "hidesFinancialValues")
      && defaults.string(forKey: "lastDatabasePath") == "/existing/portfolio.sqlite"
      && defaults.data(forKey: "recentPortfolios") == Data("saved-catalog".utf8),
      "The rename preserves language, privacy, portfolio paths and catalog bytes")
    try require(defaults.string(forKey: "costMethod") == "movingAverage",
      "Existing Cockpit preferences take precedence")
    defaults.removeObject(forKey: "recentPortfolios")
    AppIdentity.migratePreferences(in: defaults, from: legacyDomain, to: currentDomain)
    try require(defaults.data(forKey: "recentPortfolios") == nil,
      "Migration runs once and cannot resurrect removed preferences")
    try require(defaults.persistentDomain(forName: legacyDomain)?["interfaceLanguage"] as? String == "de",
      "Migration leaves the previous preference domain intact")

    try require(AppIdentity.dataDirectory(in: root).lastPathComponent == "Cockpit",
      "Fresh installations use the Cockpit support directory")
    let legacyDirectory = root.appendingPathComponent("Vermoegen", isDirectory: true)
    try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
    let database = legacyDirectory.appendingPathComponent("portfolio.sqlite")
    let bytes = Data("existing database".utf8)
    try bytes.write(to: database)
    let resolved = AppIdentity.dataDirectory(in: root)
    let unchanged = try Data(contentsOf: database)
    try require(resolved == legacyDirectory && unchanged == bytes,
      "Existing support data stays at its original path without rewriting database bytes")

    let current = MemorySecret()
    let legacy = MemorySecret("previous-token")
    let storage = MigratingSecret(current: current, legacy: legacy)
    let previous = try storage.read()
    try require(storage.contains() && previous == "previous-token",
      "Credentials saved before the rename remain accessible")
    current.rejectsWrites = true
    do { try storage.write("replacement") } catch {}
    try require(legacy.token == "previous-token" && current.token == nil,
      "A failed save preserves the previous credential")
    current.rejectsWrites = false
    try storage.write("replacement")
    let replacement = try storage.read()
    try require(replacement == "replacement" && legacy.token == nil,
      "Saving uses the new service and removes the previous credential")
    legacy.token = "stale-token"
    legacy.rejectsDeletes = true
    do { try storage.delete() } catch {}
    try require(current.token == "replacement",
      "A failed legacy deletion cannot reveal stale credentials by deleting the new entry")
    legacy.rejectsDeletes = false
    try storage.delete()
    let removed = try storage.read()
    try require(!storage.contains() && removed == nil,
      "Signing out removes credentials from both services")
  }
}
