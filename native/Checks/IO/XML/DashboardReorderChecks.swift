import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runDashboardReorderChecks() throws -> Int {
    let root = CheckPaths.repository
    let source = try String(contentsOf: ReferenceCase(id: "dashboards/dashboard-reorder").file("input/dashboard-reorder"), encoding: .utf8)
    let original = try parsePortfolioXML(source)
    try require(try exportPortfolioXML(original) == source, "Untouched dashboard XML is byte identical")
    var document = original
    let left = original.dashboards[0].columns[0], right = original.dashboards[0].columns[1]
    let a = left.widgets[0], b = left.widgets[1], c = right.widgets[0]
    document.dashboards[0].columns = [
        DashboardColumn(weight: 20, widgets: [DashboardWidget(type: "TOTAL_SUM", label: "Neu")]),
        DashboardColumn(weight: 50, widgets: [DashboardWidget(type: b.type, label: b.label, configuration: b.configuration), c, b], sourcePath: right.sourcePath),
        DashboardColumn(weight: 30, widgets: [a], sourcePath: left.sourcePath)
    ]
    let hydrated = try hydrateLegacyMetadata(document)
    try require(hydrated.dashboards == document.dashboards, "Legacy hydration never assigns positional dashboard identity to new elements")
    let output = try exportPortfolioXML(hydrated), roundtrip = try parsePortfolioXML(output)
    try require(roundtrip.dashboards[0].columns.map(\.weight) == [20, 50, 30] && roundtrip.dashboards[0].columns.map { $0.widgets.map(\.label) } == [["Neu"], ["B", "C", "B"], ["A"]], "Mixed new/imported dashboard order and cross-column move roundtrip")
    let tree = try XMLDocument(xmlString: output)
    let base = "/client/dashboards/dashboard/columns"
    func values(_ xpath: String) throws -> [String] { try tree.nodes(forXPath: xpath).compactMap(\.stringValue) }
    try require(try values(base + "/column/@extension") == ["right", "left"] && values(base + "/column[2]/unknownColumn") == ["right-data"] && values(base + "/column[3]/unknownColumn") == ["left-data"], "Column metadata follows original column identity, never insertion index")
    try require(try values(base + "/column[2]/widgets/widget/@extension") == ["C", "B"] && values(base + "/column[3]/widgets/widget/@extension") == ["A"], "Moved imported widget metadata remains attached to the correct widget")
    try require(try tree.nodes(forXPath: base + "/column/widgets/widget").count == 5 && tree.nodes(forXPath: "//unknownData").count == 3, "New nil-path duplicate-looking widget is an independent node without copied metadata")
    let aPath = base + "/column[3]/widgets/widget"
    try require(try values(aPath + "/configuration/entry/@extension") == ["keep-config"] && values(aPath + "/unknownLink/@reference") == ["../unknownData[1]"] && values(aPath + "/securityLink/@reference").count == 1, "Unknown child attributes and links survive widget movement")
    var identical = original
    identical.dashboards[0].columns[0].widgets[1].label = "A"
    identical.dashboards[0].columns[0].widgets[1].configuration = a.configuration
    identical = try parsePortfolioXML(exportPortfolioXML(identical))
    identical.dashboards[0].columns[0].widgets.swapAt(0, 1)
    let swapped = try XMLDocument(xmlString: exportPortfolioXML(identical))
    try require(try swapped.nodes(forXPath: base + "/column[1]/widgets/widget/@extension").compactMap(\.stringValue) == ["B", "A"], "Equal modeled widgets still reorder their distinct unknown metadata")
    func rejects(_ value: PortfolioDocument, _ label: String) throws {
        var rejected = false; do { _ = try exportPortfolioXML(value) } catch { rejected = true }; try require(rejected, label)
    }
    var bad = document; bad.dashboards[0].columns[1].widgets.append(b)
    try rejects(bad, "Duplicate original widget source path is rejected")
    bad = document; bad.dashboards[0].columns.append(bad.dashboards[0].columns[2])
    try rejects(bad, "Duplicate original column source path is rejected")
    bad = document; bad.dashboards[0].columns[0].widgets[0].sourcePath = "/client[1]/securities[1]/security[1]"
    try rejects(bad, "Non-widget source path cannot steal another XML object")
    bad = document; bad.dashboards[0].columns[0].sourcePath = "/missing/column"
    try rejects(bad, "Invalid original column path does not silently replace metadata")
    try output.write(to: root.appendingPathComponent(".local/oracle/native-dashboard-reorder.xml"), atomically: true, encoding: .utf8)
    // Separate PP-schema specimen: future unknown elements are preservation tests, not PP0.90 fields.
    let compatibleTree = try XMLDocument(xmlString: source)
    for node in try compatibleTree.nodes(forXPath: "//unknownColumn|//unknownData|//unknownLink|//securityLink") { node.detach() }
    var compatible = try parsePortfolioXML(compatibleTree.xmlString)
    compatible.dashboards = document.dashboards
    let compatibleOutput = try exportPortfolioXML(compatible)
    try require(try parsePortfolioXML(compatibleOutput).dashboards[0].columns.flatMap(\.widgets).count == 5, "PP-schema dashboard specimen retains all five reordered widgets")
    try compatibleOutput.write(to: root.appendingPathComponent(".local/oracle/native-dashboard-compatible.xml"), atomically: true, encoding: .utf8)
    return 13
}

struct DashboardReorderCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.dashboardreorder"
  static func run() async throws -> Int { try runDashboardReorderChecks() }
}
