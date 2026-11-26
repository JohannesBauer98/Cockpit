import FeatureRealEstate
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

struct RealEstateChecks: ViewCheckSuite {
  static let name = "features.real-estate"

  @MainActor static func run() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("real-estate.sqlite")
    let store = try PortfolioStore.createNew(url)
    var document = PortfolioDocument()
    RealEstateExample.add(to: &document)
    let day = "2026-10-31"
    let totals = RealEstateSummary(document: document, at: day, from: "2026-10-01")
    guard totals.value == 550_000, totals.debt == 158_400,
      totals.equity == 391_600, totals.cashFlow == 650
    else { throw CheckFailure(description: "Expected property totals with plan data excluded") }

    try validatePortfolioXMLMutation(document)
    try store.save(document, name: "Real estate")
    let read = try PortfolioStore.openExisting(url).snapshot().document
    guard read.realEstate == document.realEstate else {
      throw CheckFailure(description: "Expected properties and linked records after SQLite reopen")
    }
    if case .success = Result(catching: { try exportPortfolioXML(read) }) {
      throw CheckFailure(description: "PP XML export would silently drop real estate")
    }
    count += 3
  }
}

