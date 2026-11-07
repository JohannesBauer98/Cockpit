import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runDeutscheBankChecks() throws -> Int {
    let root = CheckPaths.repository
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "pdf/deutschebank").file("oracle/deutschebank"))) as! [String: Any]
    let cases = oracle["cases"] as! [[String: Any]]
    let protected: Set<String> = ["Dividende02.txt", "Dividende03.txt", "Kauf08.txt", "Kauf09.txt", "Kauf10.txt", "Kupon01.txt", "Sparplan01.txt", "Sparplan02.txt", "Verkauf01.txt"]
    func input(_ name: String) throws -> String { String(decoding: try Data(contentsOf: ReferenceCase.resolve("reference/deutschebank/" + name)), as: UTF8.self) }
    func value(_ s: String, _ scale: Decimal = 1) -> String { NSDecimalNumber(decimal: Decimal(string: s)! * scale).stringValue }
    func datetime(_ s: String?) -> String? { s.map { $0.count == 16 ? $0 + ":00" : $0 } }
    func units(_ rows: [[String: Any]]) -> [[String]] { rows.map { row in ["type","currency","amount","forexCurrency","forexAmount","exchangeRate"].map { key in let raw = row[key] as? String ?? ""; return key == "exchangeRate" && !raw.isEmpty ? value(raw) : raw } } }
    let context = ImportContext(accountId: "a", portfolioId: "p")
    var count = 0
    for c in cases {
        let name = c["file"] as! String, result = try parsePDFText(input(name), context: context)
        if protected.contains(name) {
            try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty && (result.skippedItems ?? []).isEmpty, "Deutsche Bank protected contradiction \(name)"); count += 1; continue
        }
        let original = c["transactions"] as! [[String: Any]], originalSkips = c["skippedItems"] as! [[String: Any]]
        let txs = result.transactions.filter { $0.ownerType != "account" || $0.crossEntryId == nil }
        try require(result.errors.isEmpty && (c["errors"] as! [String]).isEmpty && txs.count == original.count && (result.skippedItems ?? []).count == originalSkips.count, "Deutsche Bank counts/errors \(name): \(result.errors), \(txs.count)/\(original.count), skips\((result.skippedItems ?? []).count)/\(originalSkips.count)")
        for (tx,ref) in zip(txs,original) {
            try require(tx.type == ref["type"] as? String && tx.date == datetime(ref["date"] as? String) && tx.currency == ref["currency"] as? String && value(tx.amount,100) == ref["amount"] as? String && value(tx.shares,100000000) == ref["shares"] as? String, "Deutsche Bank exact original financial fields \(name)")
            try require(tx.note == ((ref["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }) && tx.exDate == datetime(ref["exDate"] as? String) && units(originalScaleImportUnits(tx)) == units(ref["units"] as! [[String: Any]]), "Deutsche Bank exact ordered units/note/ex-date \(name)")
            let security = result.securities.first { $0.id == tx.securityId }
            try require(security?.isin == ref["isin"] as? String && security?.wkn == ref["wkn"] as? String && security?.currency == ref["securityCurrency"] as? String && security?.name == ref["securityName"] as? String, "Deutsche Bank original security fields \(name)")
            if let pair = tx.crossEntryId {
                let cash = result.transactions.filter { $0.crossEntryId == pair && $0.ownerType == "account" }
                try require(cash.count == 1 && cash[0].amount == tx.amount && cash[0].currency == tx.currency && cash[0].date == tx.date && cash[0].shares == "0" && cash[0].units.isEmpty, "Deutsche Bank cash pair invariant \(name)")
            }
        }
        for (skip,ref) in zip(result.skippedItems ?? [], originalSkips) {
            try require(skip.date == datetime(ref["date"] as? String) && value(skip.amount,100) == ref["amount"] as? String && value(skip.shares,100000000) == ref["shares"] as? String && skip.currency == ref["currency"] as? String && skip.isin == ref["isin"] as? String && !skip.reason.isEmpty && !result.warnings.isEmpty, "Deutsche Bank visible original skip fields \(name)")
        }
        var document = PortfolioDocument(); document.accounts = [Account(id: "a", name: "Test", currency: original.first?["currency"] as? String ?? "EUR")]; document.portfolios = [Portfolio(id: "p", name: "Test", referenceAccountId: "a")]; document.securities = result.securities; document.transactions = result.transactions
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        try require(reread.transactions.count == result.transactions.count && zip(reread.transactions.sorted { $0.id < $1.id },result.transactions.sorted { $0.id < $1.id }).allSatisfy { $0.note == $1.note && $0.exDate == $1.exDate && units(originalScaleImportUnits($0)) == units(originalScaleImportUnits($1)) }, "Deutsche Bank XML metadata/unit roundtrip \(name)")
        count += 1
    }
    func reject(_ text: String, _ label: String, _ ctx: ImportContext? = nil) throws {
        let result = parsePDFText(text, context: ctx ?? context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty && (result.skippedItems ?? []).isEmpty, "Deutsche Bank atomic rejection: \(label)"); count += 1
    }
    let trade = try input("Kauf01.txt"), dividend = try input("Dividende01.txt"), statement = try input("GiroKontoauszug02.txt")
    try reject(trade.replacingOccurrences(of: "675,50", with: "675,51"), "trade net contradiction")
    try reject(trade.replacingOccurrences(of: "Provision EUR 7,90", with: "Provision CHF 7,90"), "foreign fee")
    try reject(trade.replacingOccurrences(of: "Provision EUR 7,90", with: "Provision EUR 7,90\nProvision EUR 7,90"), "duplicate fee")
    try reject(trade.replacingOccurrences(of: "Kurswert EUR 665,00", with: "Kurswert EUR 665,00\nPreisnachlass EUR -1,00"), "unmapped discount")
    try reject(trade + "\nAbrechnung: Kauf von Wertpapieren\n", "multiple trades")
    try reject(trade + "\nStorno\n", "cancellation")
    try reject(trade, "missing portfolio", ImportContext(accountId: "a"))
    try reject(trade, "wrong account currency", ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "USD"))
    try reject(trade, "existing foreign security", ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [Security(id: "s", name: "Existing", currency: "USD", isin: "DE000BASF111")]))
    try reject(dividend.replacingOccurrences(of: "64,88 EUR auf", with: "64,89 EUR auf"), "repeated payment contradiction")
    try reject(dividend.replacingOccurrences(of: "1,1339000000", with: "0,0000000000"), "zero FX")
    try reject(dividend.replacingOccurrences(of: "1,1339000000", with: "2,1339000000"), "FX contradicts printed gross")
    try reject(dividend.replacingOccurrences(of: "- 8,71 EUR", with: "+ 8,71 EUR"), "tax refund direction")
    try reject(statement.replacingOccurrences(of: "SEPA Dauerauftrag an - 40,00", with: "Unbekannte Zahlung - 40,00"), "unknown dated row cannot disappear")
    try reject(statement.replacingOccurrences(of: "SEPA Dauerauftrag an - 40,00", with: "SEPA Dauerauftrag an - 0,00"), "original failed zero row")
    try reject(statement + "\n01.12. 01.12. SEPA Überweisung an - 5,00", "truncated final row")
    let zero = try input("Vorabpauschale02.txt")
    try reject(zero.replacingOccurrences(of: "KESt-pflichtige Vorabpauschale 0,00", with: "KESt-pflichtige Vorabpauschale 1,00"), "nonzero undisclosed tax cannot skip")
    try reject(trade.replacingOccurrences(of: "EUR", with: "ZZZ"), "unknown currency")
    try reject(trade + "\nPostbank\n", "mixed issuer")
    try reject(trade.replacingOccurrences(of: "Deutsche Bank Privat- und Geschäftskunden AG", with: "Andere Bank AG"), "counterparty-only bank name")
    let partials = try input("Verkauf04.txt")
    try reject(partials.replacingOccurrences(of: "9.120,93", with: "9.120,94"), "partial execution sum")
    let foreign = "Andere Bank AG\nDeutsche Bank AG\n" + trade.replacingOccurrences(of: "Deutsche Bank Privat- und Geschäftskunden AG", with: "Andere Bank AG")
    try reject(foreign, "counterparty cannot impersonate bank issuer")
    let refund = try input("GiroKontoauszug11.txt")
    try reject(refund.replacingOccurrences(of: "Kundenreferenz + 34,30", with: "Kundenreferenz - 34,30"), "debit cannot become tax refund")
    return count
}

struct DeutscheBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.deutschebank"
  static func run() async throws -> Int { try runDeutscheBankChecks() }
}
