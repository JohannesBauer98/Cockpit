@testable import CockpitApp
import MarketDataState
import CoreGraphics
import CoreText
import Foundation
import FeatureWalkthrough
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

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
  print("\(count) localization checks passed.")
  exit(EXIT_SUCCESS)
}

}
