import ReferenceCases
import Foundation
import PortfolioIO

func runDKBChecks() throws -> Int {
    let root = CheckPaths.repository
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String, rejected: Bool = false) throws -> String {
        try String(contentsOf: ReferenceCase.resolve("reference/" + (rejected ? "import-rejections/" : "importers/") + "dkb-" + name + ".txt"), encoding: .utf8)
    }
    func rejects(_ text: String, _ reason: String) throws {
        let preview = parsePDFText(text, context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty, reason)
    }
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase.resolve("reference/dkb-protected.pp-0.90.0.json"))) as! [String: Any]
    for row in oracle["cases"] as! [[String: Any]] {
        let name = (row["file"] as! String).replacingOccurrences(of: "dkb-", with: "").replacingOccurrences(of: ".txt", with: "")
        let tx = (row["transactions"] as! [[String: Any]])[0]
        if name == "Kauf04" {
            try require(tx["amount"] as? String == "13041" && tx["fees"] as? String == "241" && 13041 - 12000 - 241 == 800, "DKB original preserves unexplained eight-euro cash difference")
        } else {
            try require((tx["failure"] as? String)?.contains("Stornierungen") == true, "DKB cancellation carries original item failure")
        }
        try rejects(input(name, rejected: true), "DKB contradictory/cancelled transaction cannot be committed: " + name)
    }
    let tax = try input("Kauf07")
    try rejects(tax.replacingOccurrences(of: "Finanztransaktionssteuer 5,71- EUR", with: ""), "DKB tax cannot silently disappear from net reconciliation")
    try rejects(tax + "\nStück 1 Zweite Aktie US0378331005 (865985)\n", "DKB second security position is ambiguous")
    let fx = try input("Kauf08")
    try rejects(fx.replacingOccurrences(of: "10919 Berlin", with: "Unbekanntes Institut"), "DKB postal identifier must be present when all other bank identifiers are absent")
    try rejects(fx.replacingOccurrences(of: "0,986", with: "0,000"), "DKB nonpositive FX rate rejected")
    try rejects(input("Verkauf04").replacingOccurrences(of: "16,08 EUR", with: "16,09 EUR"), "DKB tax refund must equal its components")
    return 8
}

struct DKBCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.dkb"
  static func run() async throws -> Int { try runDKBChecks() }
}
