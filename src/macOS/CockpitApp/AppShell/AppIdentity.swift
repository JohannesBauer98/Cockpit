import Foundation

/// Compatibility is limited to persisted state from releases before the Cockpit rename.
enum AppIdentity {
  static let bundleIdentifier = "de.johannes.cockpit"
  static let legacyBundleIdentifier = "de.johannes.vermoegen"
  private static let migrationKey = "cockpitPreferencesMigrated"

  static func migratePreferences(
    in defaults: UserDefaults = .standard,
    from legacyDomain: String = legacyBundleIdentifier,
    to currentDomain: String = bundleIdentifier
  ) {
    let previous = defaults.persistentDomain(forName: legacyDomain) ?? [:]
    let current = defaults.persistentDomain(forName: currentDomain) ?? [:]
    guard current[migrationKey] == nil else { return }
    var merged = previous.merging(current) { _, current in current }
    merged[migrationKey] = true
    defaults.setPersistentDomain(merged, forName: currentDomain)
  }

  static func dataDirectory(in applicationSupport: URL) -> URL {
    let legacy = applicationSupport.appendingPathComponent("Vermoegen", isDirectory: true)
    // Keep existing databases and retrieval metadata at their original paths.
    // New installations use Cockpit; no live SQLite files are moved or copied.
    if (try? legacy.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
      return legacy
    }
    return applicationSupport.appendingPathComponent("Cockpit", isDirectory: true)
  }
}
