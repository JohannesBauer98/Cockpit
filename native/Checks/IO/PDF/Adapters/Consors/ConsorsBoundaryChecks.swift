import ReferenceCases
import Foundation
import PortfolioIO

func runConsorsBoundaryChecks() throws -> Int {
    let root = CheckPaths.repository
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String, rejected: Bool = false) throws -> String {
        try String(contentsOf: ReferenceCase.resolve("reference/" + (rejected ? "import-rejections/" : "importers/") + "consorsbank-" + name + ".txt"), encoding: .utf8)
    }
    func rejects(_ text: String, _ reason: String) throws {
        let preview = parsePDFText(text, context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty, reason)
    }
    let legacy = try input("Kauf07")
    try rejects(legacy.replacingOccurrences(of: "COURTAGE", with: "UNBEKANNTE KOSTEN"), "Consors courtage cannot disappear from gross/net reconciliation")
    try rejects(legacy.replacingOccurrences(of: "POSTFACH 17 43", with: "UNBEKANNTES INSTITUT"), "Consors historical postal identifier required")
    let liquidity = try input("Dividende18")
    try rejects(liquidity.components(separatedBy: .newlines).filter { !$0.contains("GUTSCHRIFT AUS STEUERLIQUIDITAET") }.joined(separator: "\n"), "Reinvested fund return cannot substitute absent tax liquidity cash")
    try rejects(liquidity.replacingOccurrences(of: "1,92", with: "1,93"), "Consors tax liquidity must reconcile all five tax units to cash")
    try rejects(input("Dividende28") + "\nZweite Aktie 865985 US0378331005\n", "Consors second nominal security cannot be ignored as metadata")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "pdf/consorsbank").file("oracle/consorsbank-protected"))) as! [String: Any]
    for row in oracle["cases"] as! [[String: Any]] {
        let name = (row["file"] as! String).replacingOccurrences(of: "consorsbank-", with: "").replacingOccurrences(of: ".txt", with: "")
        let transactions = row["transactions"] as! [[String: Any]]
        switch name {
        case "Kauf28": try require(transactions.isEmpty, "Original skips zero debit despite EUR350 nominal purchase")
        case "Kauf29": try require(transactions[0]["amount"] as? String == "105945" && transactions[0]["fees"] as? String == "1945", "Original cash implies EUR1040 gross but statement prints EUR40")
        case "Verkauf14": try require(transactions[0]["type"] as? String == "SELL" && transactions[0]["amount"] as? String == "95", "Original SELL credit contradicts printed debit of EUR0.95")
        default: throw CheckFailure(description: "Unexpected protected Consors fixture")
        }
        try rejects(input(name, rejected: true), "Consors contradictory/original-skipped case remains noncommittable: " + name)
    }
    return 8
}

struct ConsorsBoundaryCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.consorsboundary"
  static func run() async throws -> Int { try runConsorsBoundaryChecks() }
}
