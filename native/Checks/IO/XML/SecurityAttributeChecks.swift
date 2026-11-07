import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runSecurityAttributeChecks() throws -> Int {
    let root = CheckPaths.repository
    let source = try String(contentsOf: ReferenceCase(id: "xml/security-attributes").file("input/security-attributes"), encoding: .utf8)
    var doc = try parsePortfolioXML(source)
    try require(doc.securityAttributeDefinitions?.count == 3 && doc.securities[0].typedAttributes?["date-field"]?.date == "2025-06-30", "Typed security date definitions exclude account duplicate ID")
    try require(doc.securities[0].typedAttributes?["limit-field"]?.limit == "125.12345678" && doc.securities[0].typedAttributes?["limit-field"]?.relationalOperator == "GREATER", "Typed limit exact original quote scale and operator")
    try require(doc.securities[0].typedAttributes?["text-field"]?.kind == "other", "Unknown attribute type is represented without discarding its XML")
    let original = doc
    doc.securityAttributeDefinitions?[0].name = "Erneute Prüfung"
    doc.securities[0].typedAttributes?["date-field"]?.date = "2025-07-31"
    doc.securities[0].typedAttributes?["limit-field"]?.limit = "130.87654321"
    doc.securities[0].typedAttributes?["limit-field"]?.relationalOperator = "SMALLER_OR_EQUAL"
    doc.securityAttributeDefinitions?.append(SecurityAttributeDefinition(id: "new-limit", name: "Neues Limit", kind: "limit", target: "name.abuchen.portfolio.model.Security"))
    doc.securities[0].typedAttributes?["new-limit"] = SecurityAttributeValue(kind: "limit", limit: "200.00000001", relationalOperator: "GREATER_OR_EQUAL")
    let output = try exportPortfolioXML(doc), reload = try parsePortfolioXML(output)
    try require(reload.securities[0].typedAttributes?["date-field"]?.date == "2025-07-31" && reload.securities[0].typedAttributes?["new-limit"]?.limit == "200.00000001", "Typed attribute edits and new definitions roundtrip")
    try require(output.contains("<columnLabel>Eigene Spalte</columnLabel>") && output.contains("<string>Unbekannter Typ bleibt erhalten</string>") && output.contains("<name>Kontodatum</name>"), "Unknown converters/values, label and other targets preserved")
    try output.write(to: root.appendingPathComponent(".local/oracle/native-security-attributes.xml"), atomically: true, encoding: .utf8)
    var legacy = original; legacy.securityAttributeDefinitions = nil; legacy.securities[0].typedAttributes = nil; legacy.accounts[0].name = "Legacy model"
    try require(try parsePortfolioXML(exportPortfolioXML(legacy)).securities[0].typedAttributes?["limit-field"]?.limit == "125.12345678", "Missing optional typed attributes retain raw metadata")
    let legacySource = source.replacingOccurrences(of: "</client>", with: "<properties><entry><string>RISK_FREE_RATE</string><string>0.02</string></entry></properties></client>")
    var snapshot = try parsePortfolioXML(legacySource)
    snapshot.properties = nil; snapshot.securityAttributeDefinitions = nil
    for i in snapshot.securities.indices { snapshot.securities[i].typedAttributes = nil }
    snapshot.securities[0].name = "SQLite-Änderung"; snapshot.transactions.removeLast()
    let hydrated = try hydrateLegacyMetadata(snapshot)
    try require(hydrated.properties?["RISK_FREE_RATE"] == "0.02" && hydrated.securityAttributeDefinitions?.count == 3 && hydrated.securities[0].typedAttributes?["limit-field"]?.limit == "125.12345678", "Legacy snapshot hydrates only missing metadata")
    try require(hydrated.transactions == snapshot.transactions && hydrated.securities[0].name == "SQLite-Änderung" && hydrated.rawXml == snapshot.rawXml, "Hydration preserves edited ledger, names and raw XML")
    try require(try hydrateLegacyMetadata(hydrated) == hydrated, "Legacy hydration is idempotent")
    var explicit = snapshot; explicit.properties = [:]; explicit.securityAttributeDefinitions = []; explicit.securities[0].typedAttributes = [:]
    let kept = try hydrateLegacyMetadata(explicit)
    try require(kept.properties == [:] && kept.securityAttributeDefinitions == [] && kept.securities[0].typedAttributes == [:], "Explicit empty metadata remains authoritative")
    let legacyExport = try parsePortfolioXML(exportPortfolioXML(snapshot))
    try require(legacyExport.properties == hydrated.properties && legacyExport.securities[0].typedAttributes?["date-field"]?.date == "2025-06-30", "Legacy snapshot export retains original properties and typed attributes")
    var cleared = original; cleared.securities[0].typedAttributes = [:]
    try require(try parsePortfolioXML(exportPortfolioXML(cleared)).securities[0].typedAttributes == nil, "Explicit empty attribute map clears values")
    for limit in ["-1", "1.000000001", "nicht numerisch", "92233720368.54775808"] {
        var invalid = original; invalid.securities[0].typedAttributes?["limit-field"]?.limit = limit
        var rejected = false; do { _ = try exportPortfolioXML(invalid) } catch { rejected = true }; try require(rejected, "Invalid attribute limit rejected: \(limit)")
    }
    var dangling = original; dangling.securityAttributeDefinitions?.removeAll { $0.id == "date-field" }
    var rejected = false; do { _ = try exportPortfolioXML(dangling) } catch { rejected = true }; try require(rejected, "Attribute definition deletion with live value rejected")
    func compareOriginal(_ model: PortfolioDocument, _ file: String) throws {
        let report = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase.resolve("reference/" + file))) as! [String: Any]
        let definitions = report["securityAttributeDefinitions"] as! [[String: String]]
        try require(definitions.count == model.securityAttributeDefinitions?.count && definitions.allSatisfy { expected in model.securityAttributeDefinitions!.contains { $0.id == expected["id"] && $0.name == expected["name"] && $0.target == expected["target"] } }, "Native attribute definitions match original PP")
        for security in report["securityAttributes"] as! [[String: Any]] {
            let item = model.securities.first { $0.id == security["securityId"] as? String }!
            for (id, expected) in security["values"] as! [String: [String: String]] {
                let actual = item.typedAttributes?[id]
                switch expected["kind"] {
                case "date": try require(actual?.date == expected["date"], "Native date attribute equals original PP")
                case "limit": try require(actual?.relationalOperator == expected["operator"] && Decimal(string: actual!.limit!)! * 100000000 == Decimal(string: expected["value"]!), "Native scaled limit/operator equals original PP")
                default: try require(actual?.kind == "other", "Unknown PP attribute remains represented")
                }
            }
        }
    }
    try compareOriginal(original, "security-attributes.pp-0.90.0.json")
    try compareOriginal(reload, "security-attributes-edited.pp-0.90.0.json")
    return 26
}

struct SecurityAttributeCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.securityattribute"
  static func run() async throws -> Int { try runSecurityAttributeChecks() }
}
