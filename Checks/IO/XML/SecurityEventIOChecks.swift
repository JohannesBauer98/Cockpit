import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runSecurityEventIOChecks() throws -> Int {
    let root = CheckPaths.repository
    func compare(_ document: PortfolioDocument, reference: String) throws {
        let data = try Data(contentsOf: ReferenceCase.resolve("reference/" + reference))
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
    let source = try String(contentsOf: ReferenceCase(id: "xml/security-events").file("input/security-events"), encoding: .utf8)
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
    let nullSource = try String(contentsOf: ReferenceCase(id: "xml/security-events-null").file("input/security-events-null"), encoding: .utf8)
    var nullDocument = try parsePortfolioXML(nullSource)
    let nullOracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "dividends/dividend-core").file("oracle/dividend-core"))) as! [String: Any]
    let originalEvents = (nullOracle["xmlRoundTrip"] as! [String: Any])["before"] as! [[String: Any]]
    for (event, row) in zip(nullDocument.securities[0].events!, originalEvents) {
        try require(event.date == (row["date"] as? String ?? "") && event.type == row["type"] as? String && event.source == row["source"] as? String && event.details == row["details"] as? String, "Nullable event fields match original PP")
        if let amount = row["amount"] as? String { try require(Decimal(string: event.amount!)! * 100 == Decimal(string: amount)! && event.paymentDate == row["paymentDate"] as? String && event.currency == row["currency"] as? String, "Nullable dividend fields match original PP") }
    }
    nullDocument.securities[0].events![0].details = "Notiz bleibt erhalten & geändert"
    nullDocument.securities[0].events!.append(SecurityEvent(date: "", type: "DIVIDEND_PAYMENT", source: "Native null dates", paymentDate: "", amount: "1.11", currency: "EUR"))
    let nullExport = try exportPortfolioXML(nullDocument), nullRoundtrip = try parsePortfolioXML(nullExport)
    try require(!nullExport.contains("<date/>") && !nullExport.contains("<paymentDate/>") && !nullExport.contains("<date></date>") && !nullExport.contains("<paymentDate></paymentDate>"), "Null dates must omit XML fields, not serialize empty LocalDate")
    try require(nullRoundtrip.securities[0].events?.count == 6 && nullRoundtrip.securities[0].events?.last?.date == "" && nullRoundtrip.securities[0].events?.last?.paymentDate == nil && nullRoundtrip.securities[0].events?[0].source == "Manuell", "Null-date edit/add preserves NOTE source and canonical nil payment")
    try nullExport.write(to: root.appendingPathComponent(".local/oracle/native-security-events-null.xml"), atomically: true, encoding: .utf8)
    var nullUnknown = try parsePortfolioXML(nullSource.replacingOccurrences(of: "<source>Fixture</source>", with: "<source>Fixture</source><future-dividend-tag>behalten</future-dividend-tag>"))
    nullUnknown.securities[0].events![2].paymentDate = nil
    let nullUnknownXML = try exportPortfolioXML(nullUnknown)
    try require(nullUnknownXML.contains("<future-dividend-tag>behalten</future-dividend-tag>"), "Null dividend date changes preserve unknown event metadata")
    let exSource = try String(contentsOf: ReferenceCase(id: "dividends/account-exdates").file("input/account-exdates"), encoding: .utf8)
    var exDocument = try parsePortfolioXML(exSource)
    let dividendIndex = exDocument.transactions.firstIndex { $0.type == "DIVIDENDS" }!, feeIndex = exDocument.transactions.firstIndex { $0.type == "FEES" }!
    try require(exDocument.transactionMetadataVersion == 1 && exDocument.transactions[dividendIndex].exDate == "2025-05-28T12:34:56" && exDocument.transactions[feeIndex].exDate == "2025-05-27T01:02:03", "Account exDate imports full time independently of transaction type")
    var legacy = exDocument; legacy.transactionMetadataVersion = nil
    for index in legacy.transactions.indices { legacy.transactions[index].exDate = nil }
    legacy.accounts[0].name = "Autoritative Kontobearbeitung"; legacy.transactions[dividendIndex].amount = "12.35"
    let hydrated = try hydrateLegacyMetadata(legacy)
    try require(hydrated.transactionMetadataVersion == 1 && hydrated.transactions[dividendIndex].exDate == "2025-05-28T12:34:56" && hydrated.accounts[0].name == legacy.accounts[0].name && hydrated.transactions[dividendIndex].amount == "12.35", "Legacy exDate hydration preserves authoritative financial edits")
    legacy.transactions[dividendIndex].exDate = "2025-05-29T00:00:00"
    try require(try hydrateLegacyMetadata(legacy).transactions[dividendIndex].exDate == "2025-05-29T00:00:00", "Legacy hydration cannot overwrite explicit exDate")
    exDocument.transactions[dividendIndex].exDate = "2025-05-29T00:00:00"
    let exExport = try exportPortfolioXML(exDocument), exRoundtrip = try parsePortfolioXML(exExport)
    try require(exRoundtrip.transactions[dividendIndex].exDate == "2025-05-29T00:00:00" && exRoundtrip.transactions[dividendIndex].note == "Dividendenhinweis & Quelle" && exRoundtrip.transactions[feeIndex].exDate == "2025-05-27T01:02:03", "Edited dividend exDate preserves note and unrelated account exDate")
    try exExport.write(to: root.appendingPathComponent(".local/oracle/native-account-exdates.xml"), atomically: true, encoding: .utf8)
    exDocument.transactions[dividendIndex].exDate = nil
    let cleared = try hydrateLegacyMetadata(exDocument)
    let clearedRoundtrip = try parsePortfolioXML(exportPortfolioXML(cleared))
    try require(cleared.transactions[dividendIndex].exDate == nil && clearedRoundtrip.transactions[dividendIndex].exDate == nil, "Intentional exDate removal cannot be resurrected from rawXml")
    let originalNativeEvents = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "dividends/dividend-native-events").file("oracle/dividend-native-events"))) as! [String: Any]
    let expectedNativeEvents = (originalNativeEvents["xmlRoundTrip"] as! [String: Any])["after"] as! [[String: Any]]
    try require(expectedNativeEvents.count == nullRoundtrip.securities[0].events!.count, "Original reloaded all native nullable events")
    for (event, row) in zip(nullRoundtrip.securities[0].events!, expectedNativeEvents) {
        try require(event.date == (row["date"] as? String ?? "") && event.paymentDate == row["paymentDate"] as? String && event.type == row["type"] as? String && event.details == row["details"] as? String && event.source == row["source"] as? String, "Original reloaded native nullable event dates and metadata")
        if let amount = row["amount"] as? String { try require(Decimal(string: event.amount!)! * 100 == Decimal(string: amount)! && event.currency == row["currency"] as? String, "Original reloaded native nullable dividend amount") }
    }
    let originalAccounts = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "dividends/dividend-native-account-exdates").file("oracle/dividend-native-account-exdates"))) as! [String: Any]
    for row in (originalAccounts["xmlRoundTrip"] as! [String: Any])["accountTransactionsAfter"] as! [[String: Any]] {
        let tx = exRoundtrip.transactions.first { $0.id == row["id"] as? String }!
        let originalDate = (row["exDate"] as? String).map { $0.count == 16 ? $0 + ":00" : $0 }
        try require(tx.exDate == originalDate && tx.type == row["type"] as? String, "Original reloaded full account exDate and type")
    }
    var badPortfolio = exDocument
    let portfolioIndex = badPortfolio.transactions.firstIndex { $0.ownerType == "portfolio" }!
    badPortfolio.transactions[portfolioIndex].exDate = "2025-05-29T00:00:00"
    var badPortfolioRejected = false
    do { _ = try exportPortfolioXML(badPortfolio) } catch { badPortfolioRejected = true }
    try require(badPortfolioRejected, "Portfolio transaction cannot silently acquire account-only exDate")
    return 17
}

struct SecurityEventIOCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.securityeventio"
  static func run() async throws -> Int { try runSecurityEventIOChecks() }
}
