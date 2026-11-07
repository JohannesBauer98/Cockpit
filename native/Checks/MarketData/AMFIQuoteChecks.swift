import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

func runAMFIQuoteChecks() throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  let root = CheckPaths.repository
  let fixture = try Data(contentsOf: ReferenceCase(id: "market/amfi-nav-fixture").file("input/amfi-nav-fixture"))
  let oracle =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/amfi-nav-fixture").file("oracle/amfi-nav-fixture")))
    as! [String: Any]
  for fund in oracle["funds"] as! [[String: Any]] {
    let golden = fund["price"] as! [String: String]
    for key in ["isin1", "isin2"] where fund[key] as? String != "-" {
      let result = try parseAMFIQuotes(fixture, isin: fund[key] as! String)
      let latest = result.latestQuote!
      let scaled = NSDecimalNumber(decimal: Decimal(string: latest.price.value)! * 100_000_000)
        .stringValue
      try check(
        result.prices == [latest.price] && latest.price.date == golden["date"]
          && scaled == golden["value"] && latest.details == .init(),
        "Original AMFI NAV/date/8-digit rounding and both ISIN positions")
    }
  }
  for isin in ["INF000000001", "INF000000002", "INF000000003", "INF000000004", "INF000000005"] {
    let result = try parseAMFIQuotes(fixture, isin: isin)
    try check(
      result.prices.isEmpty && result.latestQuote == nil && !result.warnings.isEmpty,
      "AMFI missing/zero/negative/invalid quote creates no synthetic NAV")
  }
  var rejected = false
  do { _ = try parseAMFIQuotes(fixture, isin: "INF846K01WO1", currency: "EUR") } catch {
    rejected = true
  }
  try check(rejected, "AMFI INR-only validation prevents false currency valuation")
  rejected = false
  do { _ = try parseAMFIQuotes(fixture, isin: "135762") } catch { rejected = true }
  try check(rejected, "AMFI uses ISIN rather than MFAPI scheme code")
  let duplicate = fixture + Data("\n100008;INF846K01WO1;-;Duplicate;;;99;06-Nov-2026\n".utf8)
  try check(
    try parseAMFIQuotes(duplicate, isin: "INF846K01WO1").prices.first?.value == "30.5281",
    "AMFI matches first valid record like original")
  if let path = ProcessInfo.processInfo.environment["PP_AMFI_NAV"],
    let goldenPath = ProcessInfo.processInfo.environment["PP_AMFI_ORACLE"]
  {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    let live =
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: goldenPath)))
      as! [String: Any]
    // Check a representative sample across the entire published file, including old NAVs.
    let funds = live["funds"] as! [[String: Any]]
    for index in stride(from: 0, to: funds.count, by: max(1, funds.count / 40)) {
      let fund = funds[index]
      let price = fund["price"] as! [String: String]
      guard let isin = fund["isin1"] as? String,
        isin.range(of: "^[A-Z]{2}[A-Z0-9]{9}[0-9]$", options: .regularExpression) != nil
      else { continue }
      let result = try parseAMFIQuotes(data, isin: isin)
      let firstGolden =
        funds.first { $0["isin1"] as? String == isin || $0["isin2"] as? String == isin }!["price"]
        as! [String: String]
      let latest = result.latestQuote!
      try check(
        latest.price.date == firstGolden["date"]
          && NSDecimalNumber(decimal: Decimal(string: latest.price.value)! * 100_000_000)
            .stringValue == firstGolden["value"],
        "Public AMFI sample exact to original \(price["date"]!)")
    }
  }
  return count
}

struct AMFIQuoteCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.amfiquote"
  static func run() async throws -> Int { try runAMFIQuoteChecks() }
}
