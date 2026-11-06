import Foundation
import PortfolioCore
import PortfolioIO

func runPostbankModernChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String) throws -> String { try String(contentsOf: root.appendingPathComponent("reference/importers/postbank-" + name + ".txt"), encoding: .utf8) }
    func rejects(_ text: String, _ reason: String) throws {
        let preview = parsePDFText(text, context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty, reason)
    }
    let rebate = try input("Kauf07"), charges = try input("Kauf08"), nominal = try input("Kauf09")
    try rejects(rebate.replacingOccurrences(of: "Provisions-Rabatt EUR -0,90", with: "Provisions-Rabatt EUR -0,91"), "Postbank discount cannot exceed commission")
    try rejects(rebate.replacingOccurrences(of: "Provision EUR 0,90", with: ""), "Postbank discount requires its commission")
    try rejects(rebate.replacingOccurrences(of: "Provisions-Rabatt EUR", with: "Provisions-Rabatt USD"), "Postbank rebate currency must match charge")
    try rejects(rebate.replacingOccurrences(of: "Provisions-Rabatt EUR -0,90", with: ""), "Postbank full rebate must reconcile cash")
    try rejects(charges.replacingOccurrences(of: "1.720,95", with: "1.720,96"), "Postbank modern net mismatch cannot commit")
    try rejects(charges.replacingOccurrences(of: "Fremde Spesen und Auslagen EUR 3,12", with: ""), "Postbank modern expenses cannot disappear")
    try rejects(nominal.replacingOccurrences(of: "100,50 %", with: "EUR 100,50"), "Postbank currency nominal requires explicit percent quote")
    try rejects(nominal.replacingOccurrences(of: "100,50 %", with: "101,50 %"), "Postbank nominal and quote must reconcile gross")
    try rejects(nominal.replacingOccurrences(of: "Buchung ,00", with: "Buchung ,000"), "Postbank split amount requires exactly two decimal digits")
    try rejects(nominal + "\nBuchung auf Kontonummer 123 00 mit Wertstellung 09.10.2026 EUR 3.015,00\n", "Postbank competing complete and split cash values are ambiguous")
    let multi = try input("Kauf01")
    try rejects(multi.replacingOccurrences(of: "6.062,19", with: "6.062,20"), "Invalid second Postbank trade rejects the entire file and new securities")
    try rejects(multi + "\nPostbank Köln\nUnbekannte Abrechnung\n", "Unknown final Postbank block cannot be partially skipped")
    try rejects("Wertpapier Abrechnung Kauf\n" + multi, "Orphan trade fragment before Postbank blocks cannot be skipped")
    let single = try input("Kauf02"), repeated = parsePDFText(single + "\n" + single, context: context)
    try require(repeated.errors.isEmpty && repeated.securities.count == 1 && repeated.transactions.count == 4 && Set(repeated.transactions.compactMap(\.crossEntryId)).count == 2, "Repeated security across Postbank blocks uses one security and distinct transaction pairs")
    try require(repeated.transactions.filter { $0.ownerType == "account" }.allSatisfy { $0.shares == "0" && $0.units.isEmpty }, "Every Postbank paired cash side has zero shares and no units")
    let batch = parsePDFBatch([PDFImportInput(id: "multi", filename: "Postbank.pdf", text: try input("SammelabrechnungKaufVerkauf01"))], context: context)
    let selected = assembleImportBatch(batch, including: ["multi"])
    try require(selected.preview.errors.isEmpty && selected.preview.transactions.count == 10 && selected.transactionSourceFileIds.values.allSatisfy { $0 == ["multi"] }, "All five Postbank trades preserve single-file provenance in batch selection")
    try require(assembleImportBatch(batch, including: []).preview.transactions.isEmpty, "Excluding a Postbank multi-trade file removes every block atomically")
    let rejected = try String(contentsOf: root.appendingPathComponent("reference/import-rejections/postbank-Kauf05.txt"), encoding: .utf8)
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/postbank-corpus.pp-0.90.0.json"))) as! [String: Any]
    let row = (oracle["cases"] as! [[String: Any]]).first { $0["file"] as? String == "Kauf05.txt" }!
    let tx = (row["transactions"] as! [[String: Any]])[0]
    try require(tx["amount"] as? String == "1716909" && tx["fees"] as? String == "58061" && 1725230 - 8294 - 1716909 == 27, "Original Postbank Kauf05 does not resolve the printed 27-cent gross/rebate contradiction")
    try rejects(rejected, "Postbank fund-price discount contradiction stays protected")
    return 19
}
