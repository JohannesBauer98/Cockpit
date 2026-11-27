import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runIOChecks() throws -> Int {
    let root = CheckPaths.repository
    let source = try String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8)
    var doc = try parsePortfolioXML(source)
    try require(doc.securities.count == 1 && doc.accounts.count == 1 && doc.portfolios.count == 1, "PP XML inventory")
    try require(doc.transactions.count == 9, "PP XML transaction count")
    try require(doc.securities[0].prices.last?.value == "125.125", "Exact quote scale")
    let overview = try calculateOverview(doc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"))
    try require(overview.totalValue == "2244.55" && overview.balances[0].balance == "1306.11", "Native import against original PP values")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "pdf/synthetic").file("oracle/synthetic"))) as! [String: Any]
    let expectedHolding = (oracle["holdings"] as! [[String: String]])[0], holding = overview.holdings[0], performance = oracle["performance"] as! [String: Any]
    func exact(_ value: String?, _ scaled: String, factor: Decimal) -> Bool { guard let value, let number = Decimal(string: value), let expected = Decimal(string: scaled) else { return false }; return number * factor == expected }
    try require(exact(holding.shares, expectedHolding["shares"]!, factor: 100000000) && exact(holding.price, expectedHolding["price"]!, factor: 100000000) && exact(holding.value, expectedHolding["value"]!, factor: 100), "Native holding against original PP")
    try require(abs(overview.irr! - Double(performance["irr"] as! String)! * 100) < 1e-8 && abs(overview.twr! - Double(performance["twr"] as! String)! * 100) < 1e-8, "Native period performance against original PP")
    try require(try exportPortfolioXML(doc) == source, "Untouched XML preserves exact bytes")
    doc.securities[0].name = "Native Änderung & <Metadaten>"
    let edited = try exportPortfolioXML(doc), parsed = try parsePortfolioXML(edited)
    try require(parsed.securities[0].name == doc.securities[0].name, "Escaped scalar XML edit")
    try require(parsed.transactions.count == doc.transactions.count, "Reference graph retained")
    doc.accounts.append(Account(id: "new-account", name: "Neues Konto", currency: "EUR"))
    doc.portfolios.append(Portfolio(id: "new-portfolio", name: "Neues Depot", referenceAccountId: "new-account"))
    doc.securities.append(Security(id: "new-security", name: "Native Aktie", currency: "EUR", prices: [Price(date: "2025-06-30", value: "20")]))
    doc.transactions += [Transaction(id: "new-buy-portfolio", ownerType: "portfolio", ownerId: "new-portfolio", type: "BUY", date: "2025-06-30T12:00", amount: "40", currency: "EUR", shares: "2", securityId: "new-security", crossEntryId: "new-pair"), Transaction(id: "new-buy-account", ownerType: "account", ownerId: "new-account", type: "BUY", date: "2025-06-30T12:00", amount: "40", currency: "EUR", shares: "0", securityId: "new-security", crossEntryId: "new-pair")]
    doc.watchlists = [Watchlist(id: "new-watch", name: "Favoriten", securityIds: ["new-security"])]
    doc.taxonomies = [Taxonomy(id: "new-taxonomy", name: "Aufteilung", root: Classification(id: "root-class", name: "Gesamt", children: [Classification(id: "child-class", name: "Aktien", weight: "10000", assignments: [ClassificationAssignment(vehicleId: "new-security", weight: "10000", rank: 0)])]))]
    doc.plans = [InvestmentPlan(id: "plan", name: "Sparplan", securityId: "new-security", portfolioId: "new-portfolio", accountId: "new-account", start: "2025-07-01", amount: "100")]
    doc.dashboards = [Dashboard(id: "dashboard", name: "Bericht", columns: [DashboardColumn(widgets: [DashboardWidget(type: "TOTAL_SUM", label: "Vermögen")])])]
    let structural = try exportPortfolioXML(doc), roundtrip = try parsePortfolioXML(structural)
    try require(roundtrip.transactions.count == 11 && roundtrip.accounts.count == 2, "Structural XML insertion")
    try require(roundtrip.transactions.filter { $0.crossEntryId != nil }.count == 2, "XStream forward cross-entry graph")
    try require(roundtrip.taxonomies[0].root.children[0].assignments[0].vehicleId == "new-security", "Taxonomy graph")
    try require(roundtrip.watchlists[0].securityIds == ["new-security"] && roundtrip.plans[0].amount == "100" && roundtrip.dashboards[0].name == "Bericht", "Ancillary XML models")
    var advanced = roundtrip
    let advancePlan = InvestmentPlan(id: "advance-plan", name: "Advance deposits", accountId: roundtrip.accounts[0].id,
      start: "2026-11-30", amount: "100", type: "DEPOSIT")
    advanced.plans = [advancePlan]
    let choices = try planMonthChoices(advancePlan, in: advanced, through: "2026-12-31")
    guard let december = choices.first(where: { $0.id == "2026-12" }) else {
      throw CheckFailure(description: "The December plan month is missing")
    }
    try bookPlanMonth(december, planId: advancePlan.id, bookingDate: "2026-11-27", in: &advanced) { "early-december" }
    try validatePortfolioXMLMutation(advanced)
    var blockedPlanName: String?
    do {
        _ = try exportPortfolioXML(advanced)
    } catch let error as PlanScheduleXMLExportError {
        blockedPlanName = error.planName
    }
    try require(
        blockedPlanName == advancePlan.name
            && advanced.plans[0].manuallyBookedMonths == ["early-december": "2026-12"],
        "Native validation retains the booked month and PP XML export reports the incompatible plan")
    var scheduledID = 0
    let generation = try generatePlanTransactions(advanced, planId: advancePlan.id, until: "2027-02-02") {
      scheduledID += 1
      return "scheduled-deposit-\(scheduledID)"
    }
    advanced.transactions += generation.transactions
    advanced.plans[0].transactionIds = generation.planTransactionIds
    let exchanged = try parsePortfolioXML(exportPortfolioXML(advanced))
    let exchangedPlan = exchanged.plans[0]
    try require(
        exchangedPlan.transactionIds.count == 3
            && exchangedPlan.transactionIds == advanced.plans[0].transactionIds
            && (try nextOpenPlanDate(exchangedPlan, in: exchanged)) == "2027-03-01",
        "Once the schedules agree, PP XML preserves the booking links and the next date")
    let local = root.appendingPathComponent(".local/oracle"); try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
    let evidence: [String: Any] = ["passed": true, "implementation": "Native Swift PortfolioCore + PortfolioIO", "date": "2025-06-30", "checked": ["accounts": 1, "holdings": 1, "fields": ["balance", "shares", "price", "value", "totalValue", "irr", "twr"]], "differences": [String](), "provenance": oracle["provenance"]!, "checkedAt": ISO8601DateFormatter().string(from: Date())]
    try JSONSerialization.data(withJSONObject: evidence, options: [.prettyPrinted, .sortedKeys]).write(to: local.appendingPathComponent("synthetic.native.comparison.json"), options: .atomic)
    try structural.write(to: local.appendingPathComponent("native-synthetic.xml"), atomically: true, encoding: .utf8)
    let metadata = source.replacingOccurrences(of: "</client>", with: "<unknown-metadata mode=\"preserve\"><entry>Wert &amp; Zeichen</entry></unknown-metadata></client>")
    var meta = try parsePortfolioXML(metadata); meta.accounts[0].name = "Umbenannt"
    let saved = try exportPortfolioXML(meta)
    try require(saved.contains("<unknown-metadata mode=\"preserve\"><entry>Wert &amp; Zeichen</entry></unknown-metadata>"), "Unknown XML metadata")
    let eventXML = source.replacingOccurrences(of: "</security>", with: "<events><event><date>2024-01-01</date><type>NOTE</type><details>Vorhanden</details><custom-event-field>behalten</custom-event-field></event></events><property type=\"MARKET\" name=\"XTEST\">MARKT</property></security>")
    var eventDoc = try parsePortfolioXML(eventXML)
    eventDoc.securities[0].latestFeed = "MANUAL"; eventDoc.securities[0].latestFeedURL = "https://example.invalid/quotes"; eventDoc.securities[0].feedProperties = ["GENERIC-JSON-DATE": "$.date", "GENERIC-JSON-CLOSE": "$.close"]
    let split = try previewStockSplit(eventDoc, securityId: eventDoc.securities[0].id, exDate: "2025-03-01", newShares: "2", oldShares: "1")
    let splitXML = try exportPortfolioXML(split.document), splitDoc = try parsePortfolioXML(splitXML)
    try require(splitDoc.securities[0].prices.first?.value == "50" && splitDoc.transactions.first(where: { $0.ownerType == "portfolio" && $0.type == "BUY" })?.shares == "20", "Stock split quantities/quotes survive XML")
    try require(splitDoc.securities[0].events?.count == 2 && splitXML.contains("<custom-event-field>behalten</custom-event-field>"), "Stock split preserves old event metadata")
    try require(splitDoc.securities[0].latestFeed == "MANUAL" && splitDoc.securities[0].feedProperties?["GENERIC-JSON-CLOSE"] == "$.close" && splitXML.contains("name=\"XTEST\" type=\"MARKET\">MARKT"), "Feed properties preserve non-feed metadata")
    try splitXML.write(to: local.appendingPathComponent("native-split.xml"), atomically: true, encoding: .utf8)
    let propertyXML = source.replacingOccurrences(of: "</client>", with: "<properties keep=\"yes\"><entry preserve=\"entry\"><string>RISK_FREE_RATE</string><string>0.01</string></entry><future-map-field>keep</future-map-field></properties></client>")
    var propertyDoc = try parsePortfolioXML(propertyXML)
    try require(propertyDoc.properties?["RISK_FREE_RATE"] == "0.01", "Client properties parsed")
    propertyDoc.properties?["RISK_FREE_RATE"] = "0.03"; propertyDoc.properties?["new-property"] = ""
    let propertyExport = try exportPortfolioXML(propertyDoc), propertyReload = try parsePortfolioXML(propertyExport)
    try require(propertyReload.properties?["RISK_FREE_RATE"] == "0.03" && propertyReload.properties?["new-property"] == "" && propertyExport.contains("preserve=\"entry\"") && propertyExport.contains("<future-map-field>keep</future-map-field>"), "Property map edits retain unknown metadata and empty strings")
    propertyDoc.properties = nil; propertyDoc.accounts[0].name = "Legacy model"
    try require(try parsePortfolioXML(exportPortfolioXML(propertyDoc)).properties?["RISK_FREE_RATE"] == "0.01", "Missing optional property map preserves original metadata")
    var invalid = roundtrip; invalid.securities.removeAll { $0.id == "new-security" }
    var rejected = false; do { _ = try exportPortfolioXML(invalid) } catch { rejected = true }; try require(rejected, "Dangling reference rejected")
    rejected = false; do { _ = try parsePortfolioXML("<!DOCTYPE client><client><version>70</version></client>") } catch { rejected = true }; try require(rejected, "DTD rejected")
    let duplicate = source.replacingOccurrences(of: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2", with: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1")
    rejected = false; do { _ = try parsePortfolioXML(duplicate) } catch { rejected = true }; try require(rejected, "Duplicate transaction IDs cannot silently drop a booking")
    if let path = ProcessInfo.processInfo.environment["PP_EXAMPLE_FILE"] {
        var real = try parsePortfolioXML(String(contentsOfFile: path, encoding: .utf8))
        try require(real.accounts.count == 27 && real.securities.count == 50, "Private original XML inventory")
        real.securities[0].name += " · native Prüfung"
        let exported = try exportPortfolioXML(real)
        try require(try parsePortfolioXML(exported).transactions.count == real.transactions.count, "Private graph roundtrip")
        try exported.write(to: local.appendingPathComponent("native-example.xml"), atomically: true, encoding: .utf8)
    }
    return 25
}

struct IOCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.io"
  static func run() async throws -> Int { try runIOChecks() }
}
