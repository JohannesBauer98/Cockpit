import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent("reference/importers/fintechgroupbank-" + name + ".txt"), encoding: .utf8).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }.joined(separator: "\n")
    }
    var count = 0
    func rejects(_ text: String, _ reason: String, ctx: ImportContext? = nil) throws {
        let p = parsePDFText(text, context: ctx ?? context)
        try require(!p.errors.isEmpty && p.transactions.isEmpty && p.securities.isEmpty, reason); count += 1
    }
    func changed(_ text: String, _ before: String, _ after: String) throws -> String {
        try require(text.contains(before), "FinTech mutation must change fixture: " + before)
        return text.replacingOccurrences(of: before, with: after)
    }
    let buy = try input("FlatExKauf01"), sell = try input("FlatExVerkauf01"), income = try input("FlatExDividende01")
    try rejects(changed(buy, "flatex Bank AG", "Unbekanntes Institut"), "No Flatex adapter from shared layout alone")
    try rejects(changed(buy, "flatex Bank AG", "DEGIRO B.V."), "DEGIRO is not FinTechGroupBank by shared document wording")
    try rejects(changed(buy, "760,09", "760,10"), "Flatex gross/net must reconcile")
    try rejects(changed(buy, "-760,09", "760,09"), "Buy credit is not an ordinary purchase")
    try rejects(changed(sell, "9.529,81", "-9.529,81"), "Negative-net sale needs own fees rule")
    try rejects(changed(buy, "Provision : 5,90 EUR", "Unbekannte Kosten : 5,90 EUR"), "Unknown top-level fee rejects")
    try rejects(changed(buy, "Eigene Spesen : 0,00 EUR", "Unbekannte Kosten : 0,00 EUR"), "Unknown zero fee cannot silently alter original unit structure")
    try rejects(changed(buy, "25,920000 EUR", "25,920000 USD"), "Foreign price requires proven FX semantics")
    try rejects(changed(buy, "1,000000", "1,100000"), "Declared FX incompatible with bounded EUR scope")
    try rejects(changed(buy, "29 St.", "29 EUR"), "Bond nominal cannot be read as stock shares")
    try rejects(changed(buy, "**Einbeh. Steuer: 0,00 EUR", "**Einbeh. Steuer: -1,00 EUR"), "Negative tax requires separate refund rule")
    try rejects(changed(buy, "Provision : 5,90 EUR", "Provision : 5,90 USD"), "Foreign fee rejected even if net fits")
    try rejects(buy + "\nNr.123/1 Kauf Zweite Aktie (US0378331005/865985)\nWertpapierabrechnung Kauf\n", "Second trade rejects atomic single-document import")
    try rejects(changed(buy, "Wertpapierabrechnung Kauf Fonds/Zertifikate", "Storno Wertpapierabrechnung Kauf Fonds/Zertifikate"), "Cancellation remains protected")
    try rejects(changed(buy, "Wertpapierabrechnung Kauf Fonds/Zertifikate", "Sammelabrechnung (Wertpapierkauf/-verkauf)"), "Summary statements are not enabled through single-layout similarity")
    try rejects(changed(income, "Endbetrag : 36,07 EUR", "Endbetrag : -36,07 EUR"), "Negative income stays protected")
    try rejects(changed(income, "ausschüttender/teilthesaurierender", "thesaurierender transparenter"), "Accumulation tax has separate semantics")
    try rejects(changed(income, "Bruttoausschüttung : 36,07 EUR", "Bruttoausschüttung : 36,08 EUR"), "Dividend gross/net must reconcile")
    try rejects(changed(income, "Valuta : 10.04.2019", "Valuta : 30.02.2019"), "Invalid dividend date rejects")
    try rejects(buy, "Account currency must match", ctx: ImportContext(accountId: "usd", portfolioId: "p", accountCurrency: "USD"))
    let priorSecurity = Security(id: "old", name: "Existing", currency: "USD", isin: "IE00BKM4GZ66")
    try rejects(buy, "Existing security currency needs explicit original FX evidence", ctx: ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [priorSecurity], accountCurrency: "EUR"))
    let pair = parsePDFText(buy, context: context).transactions
    try require(pair.count == 2 && pair[0].crossEntryId != nil && pair[0].crossEntryId == pair[1].crossEntryId && pair[1].shares == "0" && pair[1].units.isEmpty, "FinTech buy pair cash side has no duplicate units/shares"); count += 1
    try require(pair[0].units.map(\.amount) == ["0", "5.9", "0", "2.51"], "Explicit original zero TAX and FEE units are retained"); count += 1
    let dividend = parsePDFText(income, context: context).transactions.first
    try require(dividend?.date == "2019-04-10T00:00:00" && dividend?.exDate == "2019-03-28T00:00:00", "FinTech exDate is separate from cash date"); count += 1
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/fintechgroupbank.pp-0.90.0.json"))) as! [String: Any]
    func exactUnits(_ units: [[String: Any]]) -> [[String]] { units.map { unit in ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"].map { unit[$0] as? String ?? "" } } }
    for item in oracle["cases"] as! [[String: Any]] {
        let raw = String(decoding: try Data(contentsOf: root.appendingPathComponent("reference/importers/" + (item["file"] as! String))), as: UTF8.self)
        let native = parsePDFText(raw, context: context).transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let expected = item["transactions"] as! [[String: Any]]
        try require(native.count == expected.count, "FinTech exact original row count")
        for (tx, ref) in zip(native, expected) {
            let ex = ref["exDate"] as? String
            try require(tx.note == ref["note"] as? String && tx.exDate == ex.map { $0.count == 16 ? $0 + ":00" : $0 } && exactUnits(originalScaleImportUnits(tx)) == exactUnits(ref["units"] as! [[String: Any]]), "FinTech exact original notes/exDate/all units including zero")
        }
    }
    count += 1
    let batch = parsePDFBatch([PDFImportInput(id: "buy", filename: "buy.pdf", text: buy), PDFImportInput(id: "bad", filename: "bad.pdf", text: try changed(buy, "760,09", "760,10"))], context: context)
    try require(!assembleImportBatch(batch, including: ["buy", "bad"]).preview.errors.isEmpty && assembleImportBatch(batch, including: ["buy"]).preview.transactions.count == 2, "FinTech batch failure blocks selected document; explicit exclusion rebuilds valid pair"); count += 1
    return count
}
