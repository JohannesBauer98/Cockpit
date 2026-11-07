import Foundation
import PortfolioCore
import PortfolioIO

private struct KFintechOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: KFintechOracle.unscale(amount, by: 100), currency: currency)
        }
    }

    struct Row: Decodable {
        let type: String
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let isin: String
        let securityCurrency: String
        let securityName: String
        let note: String?
        let exDate: String?
        let units: [Unit]
        let failure: String?
    }

    struct Case: Decodable {
        let file: String
        let transactions: [Row]
        let skippedItems: [String]
        let errors: [String]
    }
    let cases: [Case]

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let number = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: number).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

func runKFintechChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/kfintech")
    let oracle = try JSONDecoder().decode(KFintechOracle.self,
        from: Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json")))
    let account = Account(id: "a", name: "Verrechnung", currency: "INR")
    let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    func fixture(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: root.appendingPathComponent(name)), as: UTF8.self)
    }
    let counts = [(656, 30), (476, 11), (764, 10)]
    try require(oracle.cases.count == counts.count, "KFintech original case inventory")
    var count = 1
    for (index, test) in oracle.cases.enumerated() {
        let result = try parsePDFText(fixture(test.file), context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let expected = counts[index]
        try require(test.errors.isEmpty && test.skippedItems.isEmpty && test.transactions.count == expected.0
            && result.errors.isEmpty && result.source == "KFintech" && (result.skippedItems ?? []).isEmpty
            && financial.count == expected.0 && result.securities.count == expected.1,
            "KFintech original preview \(test.file): \(result.errors) \(financial.count) \(result.securities.count)")
        count += 1
        let securities = Dictionary(uniqueKeysWithValues: result.securities.map { ($0.id, $0) })
        let peers = Dictionary(grouping: result.transactions.filter { $0.crossEntryId != nil && $0.ownerType == "account" },
            by: { $0.crossEntryId! })
        for (transaction, original) in zip(financial, test.transactions) {
            let security = transaction.securityId.flatMap { securities[$0] }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == KFintechOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == KFintechOracle.unscale(original.amount, by: 100)
                && transaction.shares == KFintechOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(KFintechOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.name == original.securityName,
                "KFintech original row \(test.file) \(original.date) \(original.isin) \(original.type)")
            if let pair = transaction.crossEntryId, let group = peers[pair], group.count == 1 {
                let other = group[0]
                try require(original.type != "DIVIDENDS" && transaction.ownerId == portfolio.id
                    && other.ownerId == account.id && other.ownerType == "account" && other.type == transaction.type
                    && other.date == transaction.date && other.currency == transaction.currency
                    && other.amount == transaction.amount && other.shares == "0" && other.units.isEmpty
                    && other.securityId == transaction.securityId && other.note == transaction.note,
                    "KFintech linked trade account row")
            } else {
                try require(original.type == "DIVIDENDS" && transaction.ownerId == account.id
                    && transaction.ownerType == "account" && transaction.crossEntryId == nil,
                    "KFintech standalone payout")
            }
            count += 2
        }
        let expectedWarnings = [
            ["3 Buchungen ohne", "2 Zeilen zur Bestandseröffnung", "1 nicht zu einem Fondswechsel"],
            ["1 Bestandskonsolidierung"],
            ["6 als fehlgeschlagen", "2 SIP-Kaufstornos", "1 nicht zu einem Fondswechsel"],
        ][index]
        try require(result.warnings.count == expectedWarnings.count && expectedWarnings.allSatisfy { message in
            result.warnings.contains { $0.hasPrefix(message) }
        }, "KFintech warnings for PP omissions \(test.file): \(result.warnings)")
        count += 1

        var document = PortfolioDocument()
        document.accounts = [account]
        document.portfolios = [portfolio]
        document.securities = result.securities
        document.transactions = result.transactions
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        let before = result.transactions.sorted { $0.id < $1.id }
        let after = reread.transactions.sorted { $0.id < $1.id }
        func pairs(_ rows: [Transaction]) -> Set<Set<String>> {
            Set(Dictionary(grouping: rows.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
                .values.map { Set($0.map(\.id)) })
        }
        try require(before.count == after.count && pairs(before) == pairs(after)
            && zip(before, after).allSatisfy { a, b in
                a.id == b.id && a.ownerId == b.ownerId && a.ownerType == b.ownerType && a.type == b.type
                    && a.date == b.date && a.amount == b.amount && a.currency == b.currency && a.shares == b.shares
                    && a.securityId == b.securityId && a.note == b.note && a.units == b.units
            } && Set(reread.securities.compactMap(\.isin)) == Set(result.securities.compactMap(\.isin)),
            "KFintech XML roundtrip \(test.file)")
        count += 1
    }

    let minimal = """
        Consolidated Account Statement
        KFINTECH
        Folio No: 00001
        F1-Beispielfonds - ISIN: INF084M01DK3
        07-Aug-2017 Purchase 2,000.00 100.000 20.00 100.000
        07-Aug-2017 *** Stamp Duty *** 0.10
        """
    let baseline = parsePDFText(minimal, context: context)
    try require(baseline.errors.isEmpty && baseline.transactions.count == 2
        && baseline.transactions[0].amount == "2000.1" && baseline.transactions[0].units.first?.amount == "0.1",
        "KFintech synthetic mutation control")
    count += 1
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "KFintech protects \(label): \(result.errors)")
        count += 1
    }
    try reject(minimal.replacingOccurrences(of: "KFINTECH", with: "OTHER BANK"), "issuer")
    try reject(minimal.replacingOccurrences(of: "INF084M01DK3", with: "INF084M01DK4"), "invalid ISIN checksum")
    try reject(minimal.replacingOccurrences(of: "07-Aug-2017", with: "32-Aug-2017"), "invalid date")
    try reject(minimal.replacingOccurrences(of: "0.10", with: "2,000.00"), "charge equals gross")
    try reject(minimal.replacingOccurrences(of: "100.000 20.00", with: "unreadable 20.00"), "unreadable recognized transaction")
    try reject(minimal + "\n08-Aug-2017 Unknown movement 100.00", "unknown financial movement")
    try reject(minimal + "\n08-Aug-2017 *** Stamp Duty *** (0.10)", "unassigned stamp refund")
    try reject(minimal, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: "INR"))
    try reject(minimal, "wrong account currency", in: ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: "EUR"))
    try reject(minimal, "wrong security currency", in: ImportContext(accountId: account.id, portfolioId: portfolio.id,
        existingSecurities: [Security(id: "eur", name: "Beispiel", currency: "EUR", isin: "INF084M01DK3")],
        accountCurrency: "INR"))
    print("KFintech: \(count) Prüfungen")
    return count
}

struct KFintechCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.kfintech"
  static func run() async throws -> Int { try runKFintechChecks() }
}
