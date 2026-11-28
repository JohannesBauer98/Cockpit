@testable import CockpitApp
import MarketDataState
import CoreGraphics
import CoreText
import Foundation
import FeatureWalkthrough
import Observation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import os

@MainActor func runLocalizationLaunchCheck() async throws {
if CommandLine.arguments.contains("--check-fresh-language") {
  let suiteName = "CockpitLanguageCheck.\(UUID().uuidString)"
  guard let freshDefaults = UserDefaults(suiteName: suiteName) else {
    throw CheckFailure(description: "Could not create isolated language preferences.")
  }
  try require(
    freshDefaults.string(forKey: AppLanguage.preferenceKey) == nil
      && AppLanguage.preferred(in: freshDefaults) == .english,
    "A fresh installation defaults to English")
  print("\(count) fresh-install localization check passed.")
  exit(EXIT_SUCCESS)
}

if CommandLine.arguments.contains("--check-english") {
  try WalkthroughSmokeSuite.run()
  let quoteListing = Security(id: "listing", name: "NASDAQ 100", currency: "EUR",
    isin: "IE0000000001", ticker: "DEMO.DE")
  try require(quoteWarningIdentity(quoteListing)
    == "NASDAQ 100 (ISIN: IE0000000001 · Ticker: DEMO.DE · Currency: EUR)",
    "Quote identifiers use the English currency label")
  count += try await runDataFreshnessChecks()
  try require(DataFreshnessStatus.current.title == "Data up to date", "Freshness uses English source copy")
  try require(AppLanguage.current == .english, "The saved language preference selects English")
  try require(AppSection.settings.title == "Settings", "Navigation loads the English catalog")
  try require(L10n.text("%@ is required.", "Name") == "Name is required.", "The English message is formatted")
  try require(L10n.text("Unknown key") == "Unknown key", "Missing keys use English source copy")
  try require(L10n.legacyText("Buchungen") == "Transactions", "Stored German text uses the legacy catalog")
  try checkLiveLanguageSelection()
  print("\(count) localization checks passed.")
  exit(EXIT_SUCCESS)
}

}

@MainActor private func checkLiveLanguageSelection() throws {
  let suiteName = "CockpitLanguageCheck.\(UUID().uuidString)"
  guard let defaults = UserDefaults(suiteName: suiteName) else {
    throw CheckFailure(description: "Could not create isolated language preferences.")
  }
  defer {
    AppLanguage.select(.english, in: defaults)
    defaults.removePersistentDomain(forName: suiteName)
  }

  let invalidated = OSAllocatedUnfairLock(initialState: false)
  let englishTitle = withObservationTracking {
    AppSection.settings.title
  } onChange: {
    invalidated.withLock { $0 = true }
  }
  try require(englishTitle == "Settings", "Observed navigation initially uses English")

  AppLanguage.select(.german, in: defaults)
  try require(invalidated.withLock { $0 }, "Changing language invalidates localized navigation")
  try require(AppSection.settings.title == "Einstellungen", "Navigation switches to German in the same process")
  try require(AppLanguage.current.locale.identifier == "de_DE", "The interface locale switches to German")
  try require(L10n.text("%@ is required.", "Name") == "Name fehlt.", "Formatted messages switch to German")
  try require(L10n.legacyText("Buchungen") == "Buchungen", "German history uses the original German text")
  try require(defaults.persistentDomain(forName: suiteName)?[AppLanguage.preferenceKey] as? String == "de",
    "The German selection is saved to preferences")

  AppLanguage.select(.english, in: defaults)
  try require(AppSection.settings.title == "Settings", "Navigation switches back to English in the same process")
  try require(AppLanguage.current.locale.identifier == "en_GB", "The interface locale switches back to English")
  try require(L10n.legacyText("Buchungen") == "Transactions", "Switching back selects the English legacy catalog")
}
