import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runCommerzbankBoundaryChecks() throws -> Int {
    let root = CheckPaths.repository
    func input(_ name: String, rejected: Bool = false) throws -> String { try String(contentsOf: ReferenceCase.resolve("reference/\(rejected ? "import-rejections" : "importers")/commerzbank-\(name).txt"), encoding: .utf8) }
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    var count = 0
    for file in ["Dividende01", "Dividende03", "Verkauf06", "SteuerbehandlungVonDividende05", "SteuerbehandlungVonKauf06"] {
        let result = parsePDFText(try input(file, rejected: true), context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty, "Commerzbank unsafe/zero statement remains rejected: \(file)"); count += 1
    }
    let buy = try input("Kauf01"), tax = try input("SteuerbehandlungVonDividende07")
    let single = parsePDFText(buy, context: context)
    try require(single.errors.isEmpty && single.warnings.contains { $0.contains("Vorsteuerbetrag") }, "Commerzbank pre-tax scope cannot be invisible"); count += 1
    try require(!parsePDFText(buy.replacingOccurrences(of: "EUR 2 4 , 9 6", with: "EUR 2 4 , 9 7", range: buy.range(of: "EUR 2 4 , 9 6", options: .backwards)), context: context).errors.isEmpty, "Commerzbank one-cent cash mismatch rejected"); count += 1
    try require(!parsePDFText(buy.replacingOccurrences(of: "C O M M E R Z B A N K", with: "Fremde Bank"), context: context).errors.isEmpty, "Commerzbank issuer must match"); count += 1
    try require(!parsePDFText(buy + "\n" + tax, context: context).errors.isEmpty, "Combined Commerzbank documents require the batch merger"); count += 1
    let standalone = parsePDFText(tax, context: context)
    let observed = standalone.securities[0]
    let known = Security(id: "known", name: "Bereits bekannt", currency: "EUR", wkn: observed.wkn)
    let matching = parsePDFText(tax, context: ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [known], accountCurrency: "EUR"))
    try require(matching.errors.isEmpty && matching.securities.isEmpty && matching.transactions.first?.securityId == "known", "ISIN miss falls through to existing WKN, without replacing metadata"); count += 1
    var duplicate = known; duplicate.id = "duplicate"
    let ambiguous = parsePDFText(tax, context: ImportContext(accountId: "a", existingSecurities: [known, duplicate]))
    try require(!ambiguous.errors.isEmpty && ambiguous.transactions.isEmpty, "Ambiguous existing identifier never chooses the first security"); count += 1
    duplicate.retired = true
    let retired = parsePDFText(tax, context: ImportContext(accountId: "a", existingSecurities: [known, duplicate]))
    try require(retired.errors.isEmpty && retired.transactions.first?.securityId == "known", "Unique active WKN wins over retired duplicate"); count += 1
    var byISIN = observed; byISIN.id = "isin"; byISIN.wkn = nil
    let preferred = parsePDFText(tax, context: ImportContext(accountId: "a", existingSecurities: [known, duplicate, byISIN]))
    try require(preferred.errors.isEmpty && preferred.transactions.first?.securityId == "isin", "Exact ISIN precedes WKN fallback"); count += 1
    return count + (try runCommerzbankBatchChecks())
}

struct CommerzbankBoundaryCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.commerzbankboundary"
  static func run() async throws -> Int { try runCommerzbankBoundaryChecks() }
}
