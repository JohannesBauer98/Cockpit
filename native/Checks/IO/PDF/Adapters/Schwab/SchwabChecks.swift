import Foundation
import PortfolioCore
import PortfolioIO

private struct SchwabOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: SchwabOracle.unscale(amount, by: 100), currency: currency)
        }
    }

    struct Row: Decodable {
        let type: String
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let ticker: String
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
        let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: decimal).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

func runSchwabChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/schwab")
    let account = Account(id: "a", name: "US Brokerage", currency: "USD")
    let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    var count = 0
    func fixture(_ name: String, folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ folder: URL) throws -> SchwabOracle.Case {
        let cases = try JSONDecoder().decode(SchwabOracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))).cases
        guard cases.count == 1, let test = cases.first else {
            throw CheckFailure(description: "Schwab single-case inventory mismatch")
        }
        return test
    }

    for (folder, expectedRows, expectedSecurities) in [(root, 7, 6), (root.appendingPathComponent("probes"), 3, 2)] {
        let test = try oracle(folder)
        let result = try parsePDFText(fixture(test.file, folder: folder), context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.errors.isEmpty && result.warnings.isEmpty && (result.skippedItems ?? []).isEmpty
            && result.source == "Charles Schwab & Co., Inc." && result.securities.count == expectedSecurities
            && test.transactions.count == expectedRows && financial.count == expectedRows,
            "Schwab original preview \(test.file): \(result.errors)")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == SchwabOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == SchwabOracle.unscale(original.amount, by: 100)
                && transaction.shares == SchwabOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(SchwabOracle.time)
                && transaction.units == original.units.map(\.native) && security?.ticker == original.ticker
                && security?.currency == original.securityCurrency && security?.name == original.securityName
                && security?.wkn == nil && security?.isin == nil,
                "Schwab original row \(test.file) \(original.ticker) \(original.type)")
            if original.type == "BUY", let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "Schwab purchase counter-entry")
            } else {
                try require(transaction.type == "DIVIDENDS" && transaction.ownerId == account.id
                    && transaction.ownerType == "account" && transaction.crossEntryId == nil,
                    "Schwab standalone dividend")
            }
            count += 2
        }
        var document = PortfolioDocument()
        document.accounts = [account]
        document.portfolios = [portfolio]
        document.securities = result.securities
        document.transactions = result.transactions
        let read = try parsePortfolioXML(exportPortfolioXML(document))
        func pairs(_ rows: [Transaction]) -> Set<Set<String>> {
            Set(Dictionary(grouping: rows.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
                .values.map { Set($0.map(\.id)) })
        }
        let before = result.transactions.sorted { $0.id < $1.id }
        let after = read.transactions.sorted { $0.id < $1.id }
        try require(before.count == after.count && pairs(before) == pairs(after)
            && zip(before, after).allSatisfy { a, b in
                a.id == b.id && a.ownerType == b.ownerType && a.ownerId == b.ownerId && a.type == b.type
                    && a.date == b.date && a.amount == b.amount && a.currency == b.currency
                    && a.shares == b.shares && a.securityId == b.securityId && a.note == b.note && a.units == b.units
            } && Set(read.securities.compactMap(\.ticker)) == Set(result.securities.compactMap(\.ticker)),
            "Schwab XML roundtrip \(test.file)")
        count += 1
    }

    let statement = try fixture("AccountStatement01.txt")
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Schwab protects \(label): \(result.errors)")
        count += 1
    }
    try reject(statement.replacingOccurrences(of: "Charles Schwab & Co., Inc.", with: "Fremde Bank"), "issuer")
    try reject(statement.replacingOccurrences(of: "175.9095 (0.04)", with: "175.9095 0.10 (0.04)"), "ambiguous purchase charge")
    try reject(statement.replacingOccurrences(of: "Total Transactions ($11,240.36)", with: "Total Transactions ($11,240.37)"),
        "contradictory total")
    try reject(statement.replacingOccurrences(of: "Expense ADR Pass Thru QABSY", with: "Expense ADR Pass Thru NVDA"),
        "unassigned ADR fee")
    try reject(statement.replacingOccurrences(of: "Expense ADR Pass Thru QABSY", with: "04/27 Expense ADR Pass Thru QABSY"),
        "ADR fee after explicit date boundary")
    try reject(statement.replacingOccurrences(of: "04/27 Dividend", with: "03/27 Dividend"), "out-of-period booking date")
    try reject(statement, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: "USD"))
    try reject(statement, "wrong cash currency", in: ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: "EUR"))
    try reject(statement, "wrong existing security currency", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, existingSecurities: [Security(id: "eur", name: "NVDA", currency: "EUR", ticker: "NVDA")],
        accountCurrency: "USD"))
    print("Schwab: \(count) Prüfungen")
    return count
}

struct SchwabCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.schwab"
  static func run() async throws -> Int { try runSchwabChecks() }
}
