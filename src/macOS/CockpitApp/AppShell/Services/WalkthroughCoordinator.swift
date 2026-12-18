import AppContracts
import Combine
import FeatureWalkthrough
import Foundation

/// The isolated-app override scopes tour progress alongside the isolated catalog.
@MainActor final class WalkthroughPreferences {
  static let key = "firstLaunchWalkthroughV1"
  private let defaults: UserDefaults?
  private let file: URL
  let hasExistingInstallation: Bool
  var progress: WalkthroughProgress? {
    let data = defaults?.data(forKey: Self.key)
      ?? (defaults == nil ? try? Data(contentsOf: file) : nil)
    return data.flatMap { try? JSONDecoder().decode(WalkthroughProgress.self, from: $0) }
  }

  init(directory: URL, defaults: UserDefaults?, preferenceEvidence: Bool = false) {
    self.defaults = defaults
    file = directory.appendingPathComponent("walkthrough-state.json")
    let entries = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    hasExistingInstallation = preferenceEvidence || entries.contains { $0 != "walkthrough-state.json" }
  }

  static func live() -> WalkthroughPreferences {
    if let override = ProcessInfo.processInfo.environment["COCKPIT_DATA_DIR"]
      ?? Bundle.main.object(forInfoDictionaryKey: "CockpitDataDirectory") as? String
    {
      return WalkthroughPreferences(directory: URL(fileURLWithPath: override), defaults: nil)
    }
    let directory = AppIdentity.dataDirectory(in: FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask)[0])
    // Migration writes its marker even for new installs. All other prior preferences are evidence
    // of an existing installation, including an intentionally empty recent-file list.
    let identifier = Bundle.main.bundleIdentifier ?? AppIdentity.bundleIdentifier
    let domain = UserDefaults.standard.persistentDomain(forName: identifier) ?? [:]
    let existing = domain.keys.contains {
      $0 != "cockpitPreferencesMigrated" && $0 != Self.key
    }
    return WalkthroughPreferences(
      directory: directory, defaults: .standard, preferenceEvidence: existing)
  }

  func save(_ progress: WalkthroughProgress) {
    guard let data = try? JSONEncoder().encode(progress) else { return }
    if let defaults {
      defaults.set(data, forKey: Self.key)
    } else {
      do {
        try FileManager.default.createDirectory(
          at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
      } catch {
        NSLog("Could not save walkthrough progress: %@", error.localizedDescription)
      }
    }
  }
}

@MainActor final class WalkthroughCoordinator: ObservableObject {
  let state = WalkthroughState()
  @Published private(set) var isPresented = false
  private let preferences: WalkthroughPreferences
  private var offered = false
  private var automatic = false

  init(preferences: WalkthroughPreferences) {
    self.preferences = preferences
    state.didChange = { [weak self] step in
      guard let self, automatic else { return }
      preferences.save(WalkthroughProgress(disposition: .inProgress, step: step))
    }
  }

  func offerIfNeeded(hasOpenDocument: Bool) {
    guard !offered else { return }
    offered = true
    guard !hasOpenDocument else {
      preferences.save(WalkthroughProgress(disposition: .existing))
      return
    }
    if let progress = preferences.progress {
      guard progress.disposition == .inProgress else { return }
      state.show(progress.step)
    } else if preferences.hasExistingInstallation {
      preferences.save(WalkthroughProgress(disposition: .existing))
      return
    }
    automatic = true
    preferences.save(WalkthroughProgress(disposition: .inProgress, step: state.step))
    isPresented = true
  }

  func replay() {
    guard !isPresented else { return }
    offered = true
    automatic = false
    state.restart()
    isPresented = true
  }

  func dismiss(_ disposition: WalkthroughProgress.Disposition) {
    guard isPresented else { return }
    if automatic {
      preferences.save(WalkthroughProgress(disposition: disposition, step: state.step))
    }
    isPresented = false
    automatic = false
  }

  func openedDocument() {
    // A file opened or created during the guide becomes its live document.
    // Native file-dialog cancellation leaves the current step untouched.
    if isPresented && [.welcome, .file].contains(state.step) { state.show(.overview) }
  }
}
