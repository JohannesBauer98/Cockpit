import Foundation
import PortfolioIO

func runPostbankIncomeChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String) throws -> String { try String(contentsOf: root.appendingPathComponent("reference/importers/postbank-" + name + ".txt"), encoding: .utf8) }
    func rejects(_ text: String, _ reason: String) throws {
        let preview = parsePDFText(text, context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty, reason)
    }
    let coupon = try input("Dividende13"), domestic = try input("Dividende12")
    try rejects(coupon.replacingOccurrences(of: "überweisen den Betrag von 210,44", with: "überweisen den Betrag von 210,45"), "Postbank coupon transfer must agree with credited cash")
    try rejects(coupon.replacingOccurrences(of: "78,13 USD", with: "78,14 USD"), "Printed foreign coupon tax must reconcile converted account tax")
    try rejects(coupon.replacingOccurrences(of: "1,0933000000", with: "0,0000000000"), "Postbank coupon zero FX rate fails")
    try rejects(coupon.replacingOccurrences(of: "Umrechnungskurs USD zu EUR", with: "Umrechnungskurs CHF zu EUR"), "Postbank coupon FX pair must match nominal and account currencies")
    try rejects(domestic.replacingOccurrences(of: "Kapitalertragsteuer (KESt) - 105,00 EUR", with: ""), "Missing coupon tax cannot become net cash")
    try rejects(domestic.replacingOccurrences(of: "16.000,000000 EUR A0JCCZ", with: "16.000,000000 A0JCCZ"), "Coupon nominal requires explicit currency before division by100")
    try rejects(coupon + "\n" + domestic, "Multiple coupons cannot bypass single-statement atomics")
    let joint = try input("Dividende07")
    try rejects(joint.replacingOccurrences(of: "(50,00 %)", with: "(60,00 %)"), "Untested joint allocation percentages reject")
    try rejects(joint.replacingOccurrences(of: "entspricht 50,51 EUR", with: "entspricht 50,52 EUR"), "Joint bases must sum to the declared total")
    try rejects(joint.replacingOccurrences(of: "Anteilige Berechnungsgrundlage für Axxxx Kxxxx", with: "Anteilige Berechnungsgrundlage für Gxxxx Kxxx"), "Duplicate joint holder sections reject")
    try rejects(joint + "\nAnteilige Berechnungsgrundlage für Dritte Person (50,00 %) entspricht 50,51 EUR\n", "Third holder cannot be silently skipped")
    let noHolders = joint.components(separatedBy: .newlines).filter { !$0.contains("Anteilige Berechnungsgrundlage") }.joined(separator: "\n")
    try rejects(noHolders, "Repeated tax rows require explicit joint holder allocation")
    try rejects(joint.replacingOccurrences(of: "auf 50,51 EUR 12,63- EUR", with: "auf 50,52 EUR 12,63- EUR"), "Tax calculation basis must match its holder declaration")
    try rejects(joint.replacingOccurrences(of: "5,5 % auf 12,63 EUR 0,69- EUR", with: "5,5 % auf 12,63 EUR 0,70- EUR"), "Joint solidarity charge must match its explicit base")
    try rejects(joint.replacingOccurrences(of: "Solidaritätszuschlag 5,5 % auf 12,63 EUR 0,69- EUR", with: ""), "Incomplete joint tax pair rejects")
    try rejects(joint + "\nKirchensteuer 9 % auf 12,63 EUR 1,14- EUR\n", "Joint church-tax expansion remains outside this proven group")
    let preview = parsePDFText(try input("Dividende10"), context: context)
    try require(preview.errors.isEmpty && preview.transactions.count == 1 && preview.transactions[0].units.filter { $0.type == "TAX" }.count == 4 && preview.transactions[0].units.filter { $0.type == "TAX" }.allSatisfy { $0.forexAmount == nil }, "Original joint FX income preserves four separate account-currency tax units")
    return 17
}
