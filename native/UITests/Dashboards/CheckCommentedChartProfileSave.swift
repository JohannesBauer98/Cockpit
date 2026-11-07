@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkCommentedChartProfileSave() throws {
  let xml = """
    <client><version>70</version><baseCurrency>EUR</baseCurrency>
    <settings><configurationSets>
    <entry><string>PerformanceChartView-PICKER</string><config-set><configurations>
    <config><uuid>11111111-1111-4111-8111-111111111111</uuid>
    <name>Original<!-- geschützte Metadaten -->Name</name><data>Client-totals</data></config>
    </configurations></config-set></entry>
    </configurationSets></settings></client>
    """
  let original = try parsePortfolioXML(xml)
  guard var renamed = original.chartProfiles?.first else {
    throw CheckFailure(description: "The original profile with comments is missing")
  }
  renamed.name = "Umbenannt"
  let stamp = DocumentStamp(identity: UUID(), revision: 0)
  var committed = original
  do {
    var candidate = committed
    try ChartProfileDraft.save([renamed], expected: stamp, current: stamp, to: &candidate)
    try validateChartProfileReferences(candidate)
    committed = candidate
  } catch {
    try require(
      error.localizedDescription.contains("XML-Kommentar"),
      "Preflight validation explains the embedded comment metadata")
  }
  try require(
    committed == original && (try? exportPortfolioXML(committed)) == xml,
    "Rejecting a rename preserves the profile and the full original XML")
}

struct CheckCommentedChartProfileSaveScenario: ViewCheckSuite {
  static let name = "dashboards.commentedchartprofilesave"
  static func run() throws { try checkCommentedChartProfileSave() }
}
