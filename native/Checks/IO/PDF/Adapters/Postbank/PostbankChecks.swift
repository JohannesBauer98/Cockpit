import ReferenceCases
import Foundation
import PortfolioIO

func runPostbankChecks() throws -> Int {
    let root = CheckPaths.repository
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String, rejected: Bool = false) throws -> String {
        try String(contentsOf: ReferenceCase.resolve("reference/" + (rejected ? "import-rejections/" : "importers/") + "postbank-" + name + ".txt"), encoding: .utf8)
    }
    func rejects(_ text: String, _ reason: String) throws {
        let preview = parsePDFText(text, context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty, reason)
    }
    let buy = try input("Kauf02")
    try rejects(buy.replacingOccurrences(of: "Postbank", with: "Unbekanntes Institut"), "Postbank layout does not substitute missing issuer identity")
    try rejects(buy.replacingOccurrences(of: "250,90", with: "250,91"), "Postbank cash must reconcile gross and fees")
    try rejects(buy.replacingOccurrences(of: "Provision 0,90- EUR", with: "Unbekannte Kosten 0,90- EUR"), "Postbank unrecognized fee cannot be skipped")
    try rejects(buy + "\nStück 1 Zweite Aktie US0378331005 (865985)\n", "Postbank multiple nominal positions reject")
    let fx = try input("Kauf04")
    try rejects(fx.replacingOccurrences(of: "0,8328", with: "0,0000"), "Postbank zero FX rate reject")
    try rejects(fx.replacingOccurrences(of: "(EUR/GBP)", with: "(EUR/USD)"), "Postbank FX pair must match account and security")
    let dividend = try input("Dividende01")
    try rejects(dividend.replacingOccurrences(of: "Einbehaltene Quellensteuer", with: "Unbekannte Quellensteuer"), "Postbank creditable tax is not double counted or guessed when withheld line disappears")
    for name in ["Kauf05", "DividendeStorno01"] {
        try rejects(input(name, rejected: true), "Postbank combined, modern or cancellation layout cannot partially commit: " + name)
    }
    return 9 + (try runPostbankModernChecks()) + (try runPostbankIncomeChecks()) + (try runPostbankCashChecks())
}

struct PostbankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.postbank"
  static func run() async throws -> Int { try runPostbankChecks() }
}
