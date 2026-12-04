import AppContracts
import FeatureWalkthrough
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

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
      ? "Willkommen bei Cockpit Portfolio" : "Welcome to Cockpit Portfolio"),
      "The welcome title follows the launch language")
    try require(WalkthroughStep.imports.message != ""
      && WalkthroughStep.finish.progressLabel == (AppLanguage.current == .german
        ? "Schritt 6 von 6" : "Step 6 of 6"),
      "The tour exposes localized copy and progress")

    state.show(.overview)
    state.recordInteraction("imports")
    try require(state.triedSteps.isEmpty, "Unrelated controls do not complete the current tour activity")
    state.recordInteraction("period")
    try require(state.triedSteps.contains(.overview), "Changing the actual period records a tried activity")
    state.show(.analysis)
    state.recordInteraction("allocation-view")
    try require(state.triedSteps.contains(.analysis), "The real allocation switch reports its activity through the shared guidance callback")
    state.restart()
    try require(state.step == .welcome && state.triedSteps.isEmpty, "A replay starts with fresh activity feedback")
    for viewport in [CGSize(width: 1080, height: 700), CGSize(width: 1360, height: 900)] {
      for target in [CGRect(x: 15, y: 330, width: 190, height: 30),
        CGRect(x: viewport.width - 355, y: 90, width: 330, height: 30),
        CGRect(x: 300, y: 290, width: 330, height: 30),
        CGRect(x: 0, y: viewport.height - 28, width: viewport.width, height: 28)] {
        let placement = WalkthroughPlacement.resolve(target: target, viewport: viewport,
          card: CGSize(width: 350, height: 270), centered: false)
        try require(CGRect(origin: .zero, size: viewport).contains(placement.frame)
          && !placement.frame.intersects(target),
          "Contextual cards stay inside the viewport without covering the highlighted control")
      }
    }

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
    try require(finder.isPresented && finder.state.step == .overview,
      "A document opened during the tour becomes the live portfolio without ending the guide")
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

    let emptyModel = AppModel(dataDirectory: root.appendingPathComponent("empty"), catalogDefaults: nil)
    try require(!emptyModel.databaseReady && emptyModel.document.accounts.isEmpty
      && emptyModel.document.securities.isEmpty && emptyModel.document.transactions.isEmpty,
      "An installation without a portfolio contains no generated sample data")
    let database = root.appendingPathComponent("own.sqlite")
    let store = try PortfolioStore.createNew(database)
    let document = try parsePortfolioXML(String(contentsOfFile: "src/reference/fixtures/synthetic.xml", encoding: .utf8))
    try store.save(document, name: "Own portfolio", description: "Isolated tour check")
    let model = AppModel(store: store)
    let identity = model.documentIdentity
    let revision = model.documentRevision
    let ownDocument = model.document
    let ownHistory = model.history.map(\.id)
    let navigation = WalkthroughState()
    let guide = WalkthroughCoordinator(preferences: reopenedPreferences)
    guide.replay()
    for step in WalkthroughStep.allCases {
      navigation.show(step)
      if let section = step.section { model.selection = section }
    }
    guide.openedDocument()
    guide.dismiss(.finished)
    try require(model.activeDatabaseURL == database && model.document == ownDocument
      && model.documentIdentity == identity && model.documentRevision == revision
      && model.history.map(\.id) == ownHistory,
      "Tour navigation uses the open portfolio without creating, importing or editing any data")
    try require(WalkthroughStep.overview.section == .overview
      && WalkthroughStep.imports.section == .transfer && WalkthroughStep.analysis.section == .allocation,
      "Guide destinations are the actual application sections")
    guide.replay()
    guide.state.show(.imports)
    guide.openedDocument()
    try require(guide.isPresented && guide.state.step == .imports,
      "Switching documents after file setup preserves the current guide step")
    guide.dismiss(.skipped)
    let source = try String(contentsOf: existingFile, encoding: .utf8)
    try require(source == "[]", "Existing catalog bytes remain untouched")
    let roundTrip = try JSONDecoder().decode(WalkthroughProgress.self,
      from: JSONEncoder().encode(WalkthroughProgress(disposition: .inProgress, step: .analysis)))
    try require(roundTrip == WalkthroughProgress(disposition: .inProgress, step: .analysis),
      "Resume state survives serialization")
  }
}
