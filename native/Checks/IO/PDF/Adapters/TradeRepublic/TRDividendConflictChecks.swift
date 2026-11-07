import ReferenceCases
import Foundation
import PortfolioIO

func runTRDividendConflictChecks() throws -> Int {
    let root = CheckPaths.repository
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "pdf/traderepublic").file("oracle/traderepublic-dividend-conflicts"))) as! [String: Any]
    let expectedBankCash: [String: Decimal] = ["traderepublic-Dividende12.txt": 44, "traderepublic-Dividende19.txt": 11692, "traderepublic-Dividende25.txt": 11692]
    let differences: [String: Decimal] = ["traderepublic-Dividende12.txt": -1, "traderepublic-Dividende19.txt": 1406, "traderepublic-Dividende25.txt": 1406]
    for row in oracle["cases"] as! [[String: Any]] {
        let file = row["file"] as! String
        let transactions = row["transactions"] as! [[String: Any]]
        let cash = transactions.reduce(Decimal.zero) { total, tx in total + Decimal(string: tx["amount"] as! String)! * ((tx["type"] as! String) == "BUY" ? -1 : 1) }
        try require((row["errors"] as! [String]).isEmpty && cash - expectedBankCash[file]! == differences[file]!, "Original TR dividend cash differs from printed bank settlement: " + file)
        let text = try String(contentsOf: ReferenceCase.resolve("reference/import-rejections/" + file), encoding: .utf8)
        let preview = parsePDFText(text, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty, "Contradictory TR settlement cannot produce a committable preview: " + file)
    }
    return 3
}

struct TRDividendConflictCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.trdividendconflict"
  static func run() async throws -> Int { try runTRDividendConflictChecks() }
}
