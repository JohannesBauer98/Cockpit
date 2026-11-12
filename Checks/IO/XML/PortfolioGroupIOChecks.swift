import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runPortfolioGroupIOChecks() throws -> Int {
    let root = CheckPaths.repository
    let source = try String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8)
    let original = try parsePortfolioXML(source), account = original.accounts[0].id, portfolio = original.portfolios[0].id
    let configs = "<settings><configurationSets><entry><string>client-filter-definitions</string><config-set><configurations><config><uuid>group-one</uuid><name>Gruppe Eins</name><data>\(account),\(portfolio)</data><future>retain</future></config><config><uuid>weighted</uuid><name>Gewichtet</name><data>\(portfolio):0</data></config><config><uuid>unknown</uuid><name>Unbekannt</name><data>not-an-owner</data></config></configurations></config-set></entry></configurationSets></settings>"
    let xml = source.replacingOccurrences(of: "</client>", with: configs + "</client>")
    var doc = try parsePortfolioXML(xml)
    try require(doc.portfolioGroups?.count == 1 && doc.portfolioGroups?[0].accountIds == [account] && doc.portfolioGroups?[0].portfolioIds == [portfolio], "PP configuration groups typed parsing")
    try require(doc.warnings.count == 2, "Unsupported groups warn and remain raw")
    try require(try exportPortfolioXML(doc) == xml, "Unchanged groups preserve exact XML")
    doc.portfolioGroups?[0].name = "Umbenannt"
    let edited = try exportPortfolioXML(doc)
    try require(edited.contains("<future>retain</future>") && edited.contains("<data>\(portfolio):0</data>"), "Group edit preserves unknown metadata and invalid-weight group")
    try require(try parsePortfolioXML(edited).portfolioGroups?[0].name == "Umbenannt", "Group rename survives export")
    doc.portfolioGroups?.append(PortfolioGroup(id: "group-two", name: "Konto", portfolioIds: [], accountIds: [account]))
    try require(try parsePortfolioXML(exportPortfolioXML(doc)).portfolioGroups?.count == 2, "New group saved as PP configuration")
    doc.portfolioGroups = []
    let cleared = try exportPortfolioXML(doc)
    try require(try parsePortfolioXML(cleared).portfolioGroups == [] && cleared.contains("<uuid>weighted</uuid>") && !cleared.contains("<uuid>group-one</uuid>"), "Explicit empty removes only supported groups")
    var legacy = try parsePortfolioXML(xml); legacy.portfolioGroups = nil; legacy.accounts[0].name = "Legacy edit"
    let hydrated = try hydrateLegacyMetadata(legacy)
    try require(hydrated.portfolioGroups?.count == 1 && hydrated.accounts[0].name == "Legacy edit", "Legacy hydration fills only nil group metadata")
    try require(try hydrateLegacyMetadata(doc).portfolioGroups == [], "Explicit empty group metadata remains authoritative")
    let linked = xml.replacingOccurrences(of: "</configurationSets>", with: "<entry><string>client-filter-selection</string><config-set><configurations><config><uuid>PaymentsViewModel</uuid><data>group-one</data></config></configurations></config-set></entry></configurationSets>")
    var linkedDoc = try parsePortfolioXML(linked); linkedDoc.portfolioGroups = []
    var rejected = false; do { _ = try exportPortfolioXML(linkedDoc) } catch { rejected = true }
    try require(rejected, "Deleting a referenced group fails safely")
    doc.portfolioGroups = [PortfolioGroup(id: "weighted", name: "Override", portfolioIds: [portfolio], accountIds: [])]
    rejected = false; do { _ = try exportPortfolioXML(doc) } catch { rejected = true }
    try require(rejected, "Protected invalid-weight group cannot be overwritten")
    let local = root.appendingPathComponent(".local/oracle/native-groups.xml")
    try edited.replacingOccurrences(of: "<future>retain</future>", with: "").write(to: local, atomically: true, encoding: .utf8)
    rejected = false; do { try validatePortfolioGroupRemoval("group-one", from: linkedDoc) } catch { rejected = true }
    try require(rejected, "Group editor uses same reference protection")
    let reference = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "scopes/portfolio-groups").file("oracle/portfolio-groups"))) as! [String: Any]
    let expected = reference["clientFilterDefinitions"] as! [[String: String]]
    let golden = try parsePortfolioXML(String(contentsOf: ReferenceCase(id: "scopes/portfolio-groups").file("input/portfolio-groups"), encoding: .utf8))
    let group = golden.portfolioGroups![0]
    try require(expected.first(where: { $0["id"] == group.id }) == ["id": group.id, "name": group.name, "data": (group.portfolioIds + group.accountIds).joined(separator: ",")], "Native typed group exactly matches original JAR loaded configuration")
    let nameless = try parsePortfolioXML(xml.replacingOccurrences(of: "<name>Gruppe Eins</name>", with: "<name> </name>"))
    try require(nameless.portfolioGroups == [] && nameless.warnings.count == 3, "Nameless original group stays protected")
    var removedOwner = try parsePortfolioXML(xml); removedOwner.portfolioGroups = []; removedOwner.portfolios = []
    rejected = false; do { try validatePortfolioGroupReferences(removedOwner) } catch { rejected = true }
    try require(rejected, "Protected invalid-weight group prevents deleting its portfolio before save")
    return 15 + (try runWeightedGroupIOChecks())
}

struct PortfolioGroupIOCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.portfoliogroupio"
  static func run() async throws -> Int { try runPortfolioGroupIOChecks() }
}
