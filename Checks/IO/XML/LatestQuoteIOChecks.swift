import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runLatestQuoteIOChecks() throws -> Int {
    let root = CheckPaths.repository
    let xml = try String(contentsOf: ReferenceCase(id: "xml/latest-quotes").file("input/latest-quotes"), encoding: .utf8)
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "xml/latest-quotes").file("oracle/latest-quotes"))) as! [String: Any]
    var doc = try parsePortfolioXML(xml)
    var count = 0
    func index(_ id: String) -> Int { doc.securities.firstIndex { $0.id == id }! }
    func value(_ raw: String?) -> String? {
        guard let raw, raw != "-1" else { return nil }
        return NSDecimalNumber(decimal: Decimal(string: raw)! / 100_000_000).stringValue
    }
    for row in oracle["scenarios"] as! [[String: Any]] {
        let security = doc.securities[index(row["id"] as! String)]
        if let quote = row["latest"] as? [String: String] {
            try require(security.latest == Price(date: quote["date"]!, value: value(quote["value"])!) && security.latestDetails == LatestQuoteDetails(high: value(quote["high"]), low: value(quote["low"]), volume: quote["volume"] == "-1" ? nil : quote["volume"]), "Original latest date/value/high/low/volume: \(security.id)")
        } else { try require(security.latest == nil && security.latestDetails == nil, "Original cleared latest") }
        count += 1
    }
    let shared = index("shared-latest-reference"), first = index("same-day")
    try require(doc.securities[shared].latest == doc.securities[first].latest && doc.securities[shared].latestDetails == doc.securities[first].latestDetails, "Shared latest reference resolved")
    try require(try exportPortfolioXML(doc) == xml, "Unchanged original latest XML retained byte-for-byte")
    let oldShared = doc.securities[shared]
    doc.securities[first].latest = Price(date: "2025-01-04", value: "370")
    doc.securities[first].latestDetails = LatestQuoteDetails(high: "380", low: "0", volume: "1234567890123456789")
    doc.securities[index("unavailable")].latestDetails?.volume = "-2147483648"
    let output = try exportPortfolioXML(doc), parsed = try parsePortfolioXML(output)
    try require(parsed.securities[first].latest == doc.securities[first].latest && parsed.securities[first].latestDetails == doc.securities[first].latestDetails, "Edited latest details roundtrip exactly")
    try require(parsed.securities[shared].latest == oldShared.latest && parsed.securities[shared].latestDetails == oldShared.latestDetails, "Editing shared target detaches one security only")
    var referenceEdit = try parsePortfolioXML(xml)
    referenceEdit.securities[shared].latestDetails = LatestQuoteDetails()
    let referenceParsed = try parsePortfolioXML(exportPortfolioXML(referenceEdit))
    try require(referenceParsed.securities[first].latestDetails == oldShared.latestDetails && referenceParsed.securities[shared].latestDetails == LatestQuoteDetails(), "Editing latest reference leaves definition unchanged")
    var legacy = try parsePortfolioXML(xml); legacy.securities[first].latestDetails = nil; legacy.securities[first].name = "Legacy edit"
    let hydrated = try hydrateLegacyMetadata(legacy)
    try require(hydrated.securities[first].latestDetails == oldShared.latestDetails && hydrated.securities[first].name == "Legacy edit", "Latest legacy hydration fills metadata without overwriting edits")
    legacy.securities[first].latest = Price(date: "2025-01-07", value: "400")
    let changed = try parsePortfolioXML(exportPortfolioXML(legacy))
    try require(changed.securities[first].latestDetails == LatestQuoteDetails(), "Changed legacy latest cannot inherit stale OHLC")
    var cleared = try parsePortfolioXML(xml); cleared.securities[first].latest = nil; cleared.securities[first].latestDetails = nil
    let clearedParsed = try parsePortfolioXML(exportPortfolioXML(cleared))
    try require(clearedParsed.securities[first].latest == nil && clearedParsed.securities[shared].latest == oldShared.latest, "Deleting shared latest preserves surviving reference")
    var explicit = try parsePortfolioXML(xml); explicit.securities[first].latestDetails = LatestQuoteDetails()
    try require(try hydrateLegacyMetadata(explicit).securities[first].latestDetails == LatestQuoteDetails(), "Explicit unavailable latest fields stay authoritative")
    var bad = doc; bad.securities[first].latestDetails?.volume = "1.2"
    var rejected = false; do { _ = try exportPortfolioXML(bad) } catch { rejected = true }
    try require(rejected, "Fractional volume rejected")
    bad = doc; bad.securities[first].latestDetails?.high = "-0.1"
    rejected = false; do { _ = try exportPortfolioXML(bad) } catch { rejected = true }
    try require(rejected, "Negative high uses explicit unavailable state, not numeric sentinel")
    bad = doc; bad.securities[first].latestDetails?.volume = "9223372036854775808"
    rejected = false; do { _ = try exportPortfolioXML(bad) } catch { rejected = true }
    try require(rejected, "Latest volume overflow rejected")
    try output.write(to: root.appendingPathComponent(".local/oracle/native-latest-edited.xml"), atomically: true, encoding: .utf8)
    let editedOracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "xml/latest-quotes-edited").file("oracle/latest-quotes-edited"))) as! [String: Any]
    let rows = editedOracle["securities"] as! [[String: Any]]
    let editedQuote = rows.first { $0["id"] as? String == "same-day" }!["latest"] as! [String: String]
    try require(parsed.securities[first].latest?.value == value(editedQuote["value"]) && parsed.securities[first].latestDetails == LatestQuoteDetails(high: value(editedQuote["high"]), low: value(editedQuote["low"]), volume: editedQuote["volume"]), "Original JAR loads native edited latest details exactly")
    let sharedQuote = rows.first { $0["id"] as? String == "shared-latest-reference" }!["latest"] as! [String: String]
    try require(parsed.securities[shared].latest?.value == value(sharedQuote["value"]), "Original JAR confirms retained shared latest")
    try require(parsed.securities[index("unavailable")].latestDetails?.volume == "-2147483648" && (rows.first { $0["id"] as? String == "unavailable" }?["latest"] as? [String: String])?["volume"] == "-2147483648", "Original JAR confirms legacy signed-volume overflow survives native XML")
    bad = doc; bad.securities[first].latestDetails?.volume = "-1"
    rejected = false; do { _ = try exportPortfolioXML(bad) } catch { rejected = true }
    try require(rejected, "Volume minus-one uses explicit unavailable state")
    return count + 16
}

struct LatestQuoteIOCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.latestquoteio"
  static func run() async throws -> Int { try runLatestQuoteIOChecks() }
}
