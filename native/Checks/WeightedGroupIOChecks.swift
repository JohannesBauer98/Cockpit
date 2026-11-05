import Foundation
import PortfolioCore
import PortfolioIO

func runWeightedGroupIOChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let xml = try String(contentsOf: root.appendingPathComponent("reference/portfolio-groups.xml"), encoding: .utf8)
    let original = try parsePortfolioXML(xml), portfolio = original.portfolios[0].id, account = original.accounts[0].id
    let weighted = original.portfolioGroups!.first { $0.id == "weighted" }!
    try require(weighted.weights == [portfolio: 5000] && original.portfolioGroupsMetadataVersion == 2, "PP UUID:weight parsed as exact hundredth-percent")
    try require(try exportPortfolioXML(original) == xml, "Untouched weighted group retains exact XML")
    var edited = original
    edited.portfolioGroups![0].weights = [portfolio: 2500, account: 7500]
    let changedXML = try exportPortfolioXML(edited), parsed = try parsePortfolioXML(changedXML)
    try require(parsed.portfolioGroups![0].weights == edited.portfolioGroups![0].weights, "Weighted group edits survive XML")
    edited.portfolioGroups![0].weights = [portfolio: 10000]
    let full = try exportPortfolioXML(edited)
    try require(!full.contains(":10000") && (try parsePortfolioXML(full)).portfolioGroups![0].weights == nil, "100 percent uses canonical unsuffixed PP member")
    var old = original; old.portfolioGroups = old.portfolioGroups?.filter { $0.id != "weighted" }; old.portfolioGroupsMetadataVersion = nil
    old.portfolioGroups![0].name = "Already edited"
    let hydrated = try hydrateLegacyMetadata(old)
    try require(hydrated.portfolioGroups?.count == 2 && hydrated.portfolioGroups?[0].name == "Already edited" && hydrated.portfolioGroupsMetadataVersion == 2, "Old SQLite recovers only previously unread weighted groups")
    old.portfolioGroups = []
    try require(try hydrateLegacyMetadata(old).portfolioGroups == [weighted], "Legacy empty array preserves previously protected weighted configuration")
    var cleared = original; cleared.portfolioGroups = []
    try require(try hydrateLegacyMetadata(cleared).portfolioGroups == [], "Version2 explicit empty remains authoritative")
    let emptyXML = try exportPortfolioXML(cleared)
    try require(!emptyXML.contains("<uuid>weighted</uuid>") && emptyXML.contains("<uuid>unknown</uuid>"), "Explicit deletion removes known weighted group and preserves unknown configuration")
    var authoritative = original; authoritative.portfolioGroupsMetadataVersion = nil; authoritative.portfolioGroups![1].weights = [portfolio: 7500]
    try require(try hydrateLegacyMetadata(authoritative).portfolioGroups![1].weights == [portfolio: 7500], "Legacy migration does not overwrite already edited group weights")
    var bad = original; bad.portfolioGroups![0].weights = [account: 0]
    var rejected = false; do { _ = try exportPortfolioXML(bad) } catch { rejected = true }
    try require(rejected, "Zero group weight rejected")
    bad.portfolioGroups![0].weights = ["unknown": 5000]
    rejected = false; do { _ = try exportPortfolioXML(bad) } catch { rejected = true }
    try require(rejected, "Group weight on absent member rejected")
    let malformed = try parsePortfolioXML(xml.replacingOccurrences(of: "\(portfolio):5000", with: "\(portfolio):5000,\(portfolio):2500"))
    try require(malformed.portfolioGroups?.count == 1 && malformed.warnings.count == 2, "Duplicate weighted member remains protected with warning")
    let invalid = try parsePortfolioXML(xml.replacingOccurrences(of: "\(portfolio):5000", with: "\(portfolio):10001"))
    try require(invalid.portfolioGroups?.count == 1 && invalid.warnings.count == 2, "Out-of-range original weight remains protected")
    try changedXML.write(to: root.appendingPathComponent(".local/oracle/native-weighted-groups.xml"), atomically: true, encoding: .utf8)
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/weighted-groups-edited.pp-0.90.0.json"))) as! [String: Any]
    let configs = oracle["clientFilterDefinitions"] as! [[String: String]]
    try require(configs.first { $0["id"] == "group-one" }?["data"] == "\(portfolio):2500,\(account):7500" && configs.first { $0["id"] == "weighted" }?["data"] == "\(portfolio):5000", "Original JAR loads both edited and retained weighted groups exactly")
    return 14
}
