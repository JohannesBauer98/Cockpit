import Foundation
import PortfolioCore
import PortfolioIO

func runSecurityEventIOChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func compare(_ document: PortfolioDocument, reference: String) throws {
        let data = try Data(contentsOf: root.appendingPathComponent("reference/" + reference))
        let oracle = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let rows = oracle["securityEvents"] as! [[String: Any]]
        let events = document.securities[0].events ?? []
        try require(events.count == rows.count, "Original security event count")
        for (event, expected) in zip(events, rows) {
            try require(event.date == expected["date"] as? String && event.type == expected["type"] as? String && event.details == expected["details"] as? String && event.source == expected["source"] as? String, "Original security event fields")
            try require((expected["userEditable"] as? Bool) == (event.type == "NOTE"), "Only NOTE is editable in original PP")
            if let amount = expected["amount"] as? String {
                try require(Decimal(string: event.amount!)! * 100 == Decimal(string: amount)! && event.currency == expected["currency"] as? String && event.paymentDate == expected["paymentDate"] as? String, "Dividend event metadata remains unchanged")
            }
        }
    }
    let source = try String(contentsOf: root.appendingPathComponent("reference/security-events.xml"), encoding: .utf8)
    var document = try parsePortfolioXML(source)
    try compare(document, reference: "security-events.pp-0.90.0.json")
    document.securities[0].events![0].date = "2025-01-02"
    document.securities[0].events![0].details = "Geänderte Notiz <2025>"
    document.securities[0].events!.append(SecurityEvent(date: "2025-04-01", type: "NOTE", details: "Neue Notiz"))
    let exported = try exportPortfolioXML(document)
    try compare(parsePortfolioXML(exported), reference: "security-events-edited.pp-0.90.0.json")
    try exported.write(to: root.appendingPathComponent(".local/oracle/native-security-events-edited.xml"), atomically: true, encoding: .utf8)
    document.securities[0].events!.removeFirst()
    let deleted = try parsePortfolioXML(exportPortfolioXML(document))
    try require(deleted.securities[0].events!.map(\.type) == ["STOCK_SPLIT", "DIVIDEND_PAYMENT", "NOTE"] && deleted.securities[0].events!.last?.details == "Neue Notiz", "Deleting own note retains split and imported dividend events")
    var unknown = try parsePortfolioXML(source.replacingOccurrences(of: "<source>Manuell</source>", with: "<source>Manuell</source><future-field key=\"kept\">Wert</future-field>"))
    unknown.securities[0].events![0].details = "Bearbeitet"
    try require(try exportPortfolioXML(unknown).contains("<future-field key=\"kept\">Wert</future-field>"), "NOTE edit preserves unknown child metadata")
    let aliased = source.replacingOccurrences(of: "</events>", with: "<event reference=\"../event\"/></events>")
    var referenced = try parsePortfolioXML(aliased)
    referenced.securities[0].events!.removeFirst()
    var rejected = false
    do { _ = try exportPortfolioXML(referenced) } catch { rejected = true }
    try require(rejected, "Deleting referenced NOTE must reject export")
    return 5
}
