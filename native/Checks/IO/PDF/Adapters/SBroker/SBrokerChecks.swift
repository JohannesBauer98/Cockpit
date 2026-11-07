import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runSBrokerChecks() throws -> Int {
    let root = CheckPaths.repository
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String) throws -> String {
        try String(contentsOf: ReferenceCase.resolve("reference/importers/sbroker-" + name + ".txt"), encoding: .utf8)
    }
    let trade = try input("Kauf17")
    try require(!parsePDFText(trade.replacingOccurrences(of: "1,1438", with: "0,0000"), context: context).errors.isEmpty, "S Broker zero FX rate rejected")
    try require(!parsePDFText(trade.replacingOccurrences(of: "(EUR/USD)", with: "(EUR/CHF)"), context: context).errors.isEmpty, "S Broker FX pair must match security currency")
    let missingRate = trade.components(separatedBy: .newlines).filter { !$0.contains("Devisenkurs") }.joined(separator: "\n")
    try require(!parsePDFText(missingRate, context: context).errors.isEmpty, "S Broker foreign trade cannot infer FX from cash/quantity")
    let rebate = try input("Kauf09")
    try require(!parsePDFText(rebate.replacingOccurrences(of: "424,27 EUR", with: "424,28 EUR"), context: context).errors.isEmpty, "S Broker fund rebate must reconcile bank debit")
    let dividend = try input("Dividende02")
    try require(!parsePDFText(dividend.replacingOccurrences(of: "EUR 52,36", with: "EUR 52,37"), context: context).errors.isEmpty, "S Broker legacy dividend must reconcile all taxes to bank net")
    let noCreditedTax = dividend.components(separatedBy: .newlines).filter { !$0.contains("davon anrechenbare US-Quellensteuer") }.joined(separator: "\n")
    try require(!parsePDFText(noCreditedTax, context: context).errors.isEmpty, "Unmapped raw withholding tax cannot silently replace original credited-tax semantics")
    return 6 + (try runSBrokerAdditionalChecks())
}

struct SBrokerCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.sbroker"
  static func run() async throws -> Int { try runSBrokerChecks() }
}
