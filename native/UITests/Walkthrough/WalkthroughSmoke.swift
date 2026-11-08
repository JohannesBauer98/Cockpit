import AppContracts
import FeatureWalkthrough
import Foundation
import PortfolioCore
import PortfolioIO

@testable import CockpitApp

struct WalkthroughSmokeSuite: ViewCheckSuite {
  static let name = "view.walkthrough"

  @MainActor static func run() throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("walkthrough-check-" + UUID().uuidString)
    let suite = "walkthrough-defaults-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer {
      try? FileManager.default.removeItem(at: root)
      defaults.removePersistentDomain(forName: suite)
    }

    let state = WalkthroughState()
    var changes: [WalkthroughStep] = []
    state.didChange = { changes.append($0) }
    state.back()
    try require(state.step == .welcome && changes.isEmpty, "Back cannot leave the first tour step")
    for _ in 0..<5 { state.next() }
    state.next()
    try require(state.step == .finish && changes.count == 5,
      "The six-step tour has a bounded final step")
    state.back()
    try require(state.step == .analysis && changes.count == 6, "Back revisits the previous step")
    try require(WalkthroughStep.allCases.count == 6
      && WalkthroughStep.allCases.map(\.index) == Array(0..<6),
      "The progress indicator has exactly six stable positions")
    try require(WalkthroughStep.welcome.title == (AppLanguage.current == .german
      ? "Willkommen bei Cockpit" : "Welcome to Cockpit"),
      "The welcome title follows the launch language")
    try require(WalkthroughStep.imports.message != ""
      && WalkthroughStep.finish.progressLabel == (AppLanguage.current == .german
        ? "Schritt 6 von 6" : "Step 6 of 6"),
      "The tour exposes localized copy and progress")

    let preferences = WalkthroughPreferences(directory: root, defaults: nil)
    let coordinator = WalkthroughCoordinator(preferences: preferences)
    coordinator.offerIfNeeded(hasOpenDocument: false)
    try require(coordinator.isPresented && preferences.progress?.disposition == .inProgress,
      "A clean installation is offered an optional tour")
    coordinator.state.show(.imports)
    let reopenedPreferences = WalkthroughPreferences(directory: root, defaults: nil)
    let resumed = WalkthroughCoordinator(preferences: reopenedPreferences)
    resumed.offerIfNeeded(hasOpenDocument: false)
    try require(resumed.isPresented && resumed.state.step == .imports,
      "An interrupted tour resumes at the saved step, despite its progress file existing")
    resumed.dismiss(.skipped)
    let skipped = WalkthroughCoordinator(preferences: reopenedPreferences)
    skipped.offerIfNeeded(hasOpenDocument: false)
    try require(!skipped.isPresented, "A skipped tour is not offered on the next launch")
    let beforeReplay = try Data(contentsOf: root.appendingPathComponent("walkthrough-state.json"))
    skipped.replay()
    skipped.state.show(.finish)
    skipped.dismiss(.finished)
    let afterReplay = try Data(contentsOf: root.appendingPathComponent("walkthrough-state.json"))
    try require(beforeReplay == afterReplay && !skipped.isPresented,
      "Manual replay leaves the first-run disposition and resume point untouched")

    let completionDirectory = root.appendingPathComponent("complete")
    let completedPreferences = WalkthroughPreferences(directory: completionDirectory, defaults: nil)
    let completed = WalkthroughCoordinator(preferences: completedPreferences)
    completed.offerIfNeeded(hasOpenDocument: false)
    completed.state.show(.finish)
    completed.dismiss(.finished)
    let nextLaunch = WalkthroughCoordinator(preferences: completedPreferences)
    nextLaunch.offerIfNeeded(hasOpenDocument: false)
    try require(!nextLaunch.isPresented && completedPreferences.progress?.disposition == .finished,
      "Finishing is remembered across launches")
    let finder = WalkthroughCoordinator(preferences: WalkthroughPreferences(
      directory: root.appendingPathComponent("finder"), defaults: nil))
    finder.offerIfNeeded(hasOpenDocument: false)
    finder.openedDocument()
    try require(!finder.isPresented, "A late Finder document dismisses the automatic tour")
    let openAtLaunch = WalkthroughCoordinator(preferences: WalkthroughPreferences(
      directory: root.appendingPathComponent("open"), defaults: nil))
    openAtLaunch.offerIfNeeded(hasOpenDocument: true)
    try require(!openAtLaunch.isPresented, "Opening an existing document takes precedence")

    let existingDirectory = root.appendingPathComponent("existing")
    try FileManager.default.createDirectory(at: existingDirectory, withIntermediateDirectories: true)
    let existingFile = existingDirectory.appendingPathComponent("recent-portfolios.json")
    try Data("[]".utf8).write(to: existingFile)
    let existing = WalkthroughCoordinator(preferences: WalkthroughPreferences(
      directory: existingDirectory, defaults: nil))
    existing.offerIfNeeded(hasOpenDocument: false)
    try require(!existing.isPresented, "An existing empty catalog does not trigger onboarding on upgrade")
    let migrated = WalkthroughCoordinator(preferences: WalkthroughPreferences(
      directory: root.appendingPathComponent("migrated"), defaults: defaults, preferenceEvidence: true))
    migrated.offerIfNeeded(hasOpenDocument: false)
    try require(!migrated.isPresented, "Migrated preferences identify an existing installation")

    let savedPreferences = UserDefaults.standard.dictionaryRepresentation()
    let sample = try WalkthroughSample()
    let document = sample.model.document
    let options = sample.model.options
    let expected = try calculateOverview(document, options: options)
    try require(sample.model.overview == expected
      && sample.allocation.totalValue == expected.totalValue,
      "Native chart and allocation values are computed by existing Core rules")
    sample.model.period = .month
    let monthly = try calculateOverview(document, options: sample.model.options)
    try require(sample.model.period == .month && sample.model.overview == monthly,
      "Sample chart period changes recalculate only the in-memory report")
    sample.model.period = .custom
    sample.model.customStartDate = WorkbenchFormat.day("2025-05-01")!
    try require(sample.model.options.from == "2025-04-30",
      "The sample custom period uses the native inclusive-start convention")
    var edited = document
    edited.accounts.removeAll()
    sample.model.document = edited
    sample.model.createDatabase(root.appendingPathComponent("must-not-exist.sqlite"))
    sample.model.updateAllQuotes()
    try require(sample.model.document == document
      && !FileManager.default.fileExists(atPath: root.appendingPathComponent("must-not-exist.sqlite").path)
      && sample.model.activeDatabaseURL == nil && sample.model.recentPortfolios.isEmpty
      && !sample.model.quoteUpdating,
      "The sample adapter cannot edit, create a file, remember portfolios or download quotes")
    try require(NSDictionary(dictionary: UserDefaults.standard.dictionaryRepresentation()).isEqual(to: savedPreferences),
      "Constructing and using the sample does not change application preferences")
    let source = try String(contentsOf: existingFile, encoding: .utf8)
    try require(source == "[]", "Existing catalog bytes remain untouched")
    let roundTrip = try JSONDecoder().decode(WalkthroughProgress.self,
      from: JSONEncoder().encode(WalkthroughProgress(disposition: .inProgress, step: .analysis)))
    try require(roundTrip == WalkthroughProgress(disposition: .inProgress, step: .analysis),
      "Resume state survives serialization")
  }
}
