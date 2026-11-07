import Foundation
import PortfolioCore
import PortfolioIO

private struct TRCorrectionOracle: Decodable {
    struct Row: Decodable {
        struct Unit: Decodable {
            let type: String
            let amount: String
            let currency: String
            let forexAmount: String?
            let forexCurrency: String?
            let exchangeRate: String?

            var native: TransactionUnit {
                TransactionUnit(type: type, amount: TRCorrectionOracle.unscale(amount, by: 100),
                    currency: currency, forexAmount: forexAmount.map { TRCorrectionOracle.unscale($0, by: 100) },
                    forexCurrency: forexCurrency, exchangeRate: exchangeRate.map { TRCorrectionOracle.unscale($0, by: 1) })
            }
        }

        let type: String
        let date: String
        let amount: String
        let currency: String
        let shares: String
        let isin: String
        let securityCurrency: String
        let securityName: String
        let exDate: String?
        let failure: String?
        let units: [Unit]

        var native: Transaction {
            Transaction(id: "existing", ownerType: "account", ownerId: "cash", type: type,
                date: date + ":00", amount: TRCorrectionOracle.unscale(amount, by: 100),
                currency: currency, shares: TRCorrectionOracle.unscale(shares, by: 100_000_000),
                securityId: "security", note: "Vorhandene Originalnotiz", units: units.map(\.native),
                exDate: exDate.map { $0 + ":00" })
        }

        var portfolio: PortfolioDocument {
            var result = PortfolioDocument()
            result.accounts = [Account(id: "cash", name: "Verrechnung", currency: currency)]
            result.securities = [Security(id: "security", name: securityName, currency: securityCurrency, isin: isin)]
            result.transactions = [native]
            return result
        }
    }

    struct Case: Decodable {
        let file: String
        let transactions: [Row]?
    }
    let cases: [Case]

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: decimal).stringValue
    }
}

func runTradeRepublicCorrectionChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference")
    let oracle = try JSONDecoder().decode(TRCorrectionOracle.self,
        from: Data(contentsOf: root.appendingPathComponent("traderepublic-corrections.pp-0.90.0.json")))

    func evidence(_ file: String) throws -> (String, TRCorrectionOracle.Row) {
        let raw = String(decoding: try Data(contentsOf: root.appendingPathComponent("traderepublic-complete/fixtures").appendingPathComponent(file)), as: UTF8.self)
        guard let row = oracle.cases.first(where: { $0.file == file })?.transactions?.first else {
            throw CheckFailure(description: "Missing PP dividend correction row \(file)")
        }
        return (raw, row)
    }
    func preview(_ raw: String, _ document: PortfolioDocument) throws -> TradeRepublicDividendCorrectionPreview {
        guard let preview = try previewTradeRepublicDividendCorrection(raw, in: document, accountId: "cash") else {
            throw CheckFailure(description: "Missing Trade Republic correction preview")
        }
        return preview
    }
    var count = 0
    func expectFailure(_ label: String, _ message: String? = nil, _ action: () throws -> Void) throws {
        do {
            try action()
        } catch {
            try require(message.map { error.localizedDescription.contains($0) } ?? true,
                "Trade Republic correction rejection \(label): \(error)")
            count += 1
            return
        }
        throw CheckFailure(description: "Trade Republic correction accepted \(label)")
    }
    for (file, oldDate) in [("DividendeStorno02.txt", "2020-05-04T00:00:00"), ("DividendeStorno03.txt", "2024-01-01T00:00:00")] {
        let (raw, row) = try evidence(file)
        var portfolio = row.portfolio
        portfolio.transactions[0].date = oldDate
        let correction = try preview(raw, portfolio)
        try require(row.failure?.contains("manuell löschen") == true && correction.kind == .cancellation
            && correction.replacement == nil && correction.original == portfolio.transactions[0]
            && correction.isin == row.isin && correction.bookingDate == row.native.date,
            "Trade Republic original cancellation guidance and exact reversal candidate \(file)")
        let updated = try applyTradeRepublicDividendCorrection(correction, to: portfolio)
        try require(updated.transactions.isEmpty && updated.securities == portfolio.securities
            && updated.accounts == portfolio.accounts, "Trade Republic cancellation removes exactly one dividend \(file)")
        let reread = try parsePortfolioXML(exportPortfolioXML(updated))
        try require(reread.transactions.isEmpty, "Trade Republic cancellation XML roundtrip \(file)")
        count += 3
        try expectFailure("replayed cancellation \(file)", "keine eindeutige") { _ = try preview(raw, updated) }
        var noEx = portfolio
        noEx.transactions[0].exDate = nil
        try expectFailure("missing original ex date \(file)", "keine eindeutige") { _ = try preview(raw, noEx) }
        var changed = portfolio
        changed.transactions[0].note = "Geändert"
        try expectFailure("stale cancellation \(file)", "seit der Vorschau geändert") {
            _ = try applyTradeRepublicDividendCorrection(correction, to: changed)
        }
    }
    let (raw, row) = try evidence("Dividende32.txt")
    var portfolio = row.portfolio
    let expected = row.native
    // The original JAR supplies only the replacement dividend.
    // The plausible prior split serves as a synthetic matching case.
    portfolio.transactions[0].units.remove(at: 2)
    portfolio.transactions[0].amount = "9.51"
    let correction = try preview(raw, portfolio)
    try require(row.failure == nil && correction.kind == .reclassification
        && correction.original == portfolio.transactions[0] && correction.replacement == expected,
        "Trade Republic reclassification financial fields and ordered units match PP")
    let updated = try applyTradeRepublicDividendCorrection(correction, to: portfolio)
    try require(updated.transactions == [expected] && updated.securities == portfolio.securities,
        "Trade Republic reclassification preserves original identity and other records")
    let reread = try parsePortfolioXML(exportPortfolioXML(updated))
    try require(reread.transactions.count == 1 && reread.transactions[0].id == expected.id
        && reread.transactions[0].units == expected.units && reread.transactions[0].exDate == expected.exDate
        && reread.transactions[0].amount == expected.amount,
        "Trade Republic reclassification XML roundtrip")
    let additive = parsePDFText(raw, context: ImportContext(accountId: "cash", existingSecurities: portfolio.securities))
    try require(additive.transactions.isEmpty && additive.securities.isEmpty && additive.errors.count == 1,
        "Trade Republic reclassification remains blocked in additive PDF imports")
    count += 4
    try expectFailure("duplicate reclassification", "bereits die korrigierten Beträge") { _ = try preview(raw, updated) }
    var ambiguous = portfolio
    var other = portfolio.transactions[0]
    other.id = "duplicate"
    ambiguous.transactions.append(other)
    try expectFailure("ambiguous candidate", "keine eindeutige") {
        _ = try applyTradeRepublicDividendCorrection(correction, to: ambiguous)
    }
    var wrongTarget = portfolio
    wrongTarget.accounts[0].currency = "USD"
    try expectFailure("wrong account currency", "Verrechnungskonto") { _ = try preview(raw, wrongTarget) }
    let altered = raw.replacingOccurrences(of: "GESAMTE STEUERN 2,98 EUR", with: "GESAMTE STEUERN 3,98 EUR")
    try expectFailure("contradictory tax total", "Steuersumme") { _ = try preview(altered, portfolio) }
    let (complex, conflicting) = try evidence("DividendeStorno01.txt")
    try require(conflicting.failure?.contains("manuell löschen") == true,
        "PP blocks cancellation with additional tax refund")
    count += 1
    try expectFailure("unsupported tax optimization") { _ = try preview(complex, conflicting.portfolio) }
    print("Trade-Republic-Dividendenkorrekturen: \(count) Prüfungen")
    return count
}

struct TradeRepublicCorrectionCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.traderepubliccorrection"
  static func run() async throws -> Int { try runTradeRepublicCorrectionChecks() }
}
