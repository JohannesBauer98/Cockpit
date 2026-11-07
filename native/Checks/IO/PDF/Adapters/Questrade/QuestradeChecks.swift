import Foundation
import PortfolioCore
import PortfolioIO

private struct QuestradeOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: QuestradeOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { QuestradeOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { QuestradeOracle.unscale($0, by: 1) })
        }
    }

    struct Row: Decodable {
        let type: String
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let isin: String?
        let wkn: String?
        let ticker: String?
        let securityCurrency: String?
        let securityName: String?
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

private struct QuestradeCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runQuestradeChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/questradegroup")
    let accounts = [Account(id: "cad", name: "CAD", currency: "CAD"), Account(id: "usd", name: "USD", currency: "USD")]
    let byCurrency = Dictionary(uniqueKeysWithValues: accounts.map { ($0.currency, $0.id) })
    let portfolio = Portfolio(id: "p", name: "Questrade", referenceAccountId: "cad")
    func context(_ currency: String) -> ImportContext {
        ImportContext(accountId: byCurrency[currency]!, portfolioId: portfolio.id, accountCurrency: currency)
    }
    let oracle = try JSONDecoder().decode(QuestradeOracle.self,
        from: Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json")))
    let coverage = try JSONDecoder().decode(QuestradeCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let classified = coverage.oracleMatched + coverage.protected
    let accepted = oracle.cases.filter { coverage.oracleMatched.contains($0.file) }
    let blocked = oracle.cases.filter { coverage.protected.contains($0.file) }
    try require(accepted.flatMap(\.transactions).count == 10
        && blocked.flatMap(\.transactions).count == 2
        && blocked.flatMap(\.errors).count == 1
        && oracle.cases.allSatisfy { $0.skippedItems.isEmpty },
        "Questrade native coverage and original errors")
    try require(Set(classified).count == 13 && classified.count == 13
        && Set(coverage.protected) == ["Buy03.txt", "Buy06.txt", "Buy07.txt"]
        && Set(classified) == Set(oracle.cases.map(\.file)), "Questrade complete public corpus inventory")

    var count = 2
    func fixture(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: root.appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context("CAD"))
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Questrade protects \(label): \(result.errors)")
        count += 1
    }

    for test in blocked {
        try reject(try fixture(test.file), test.file)
    }

    func check(_ test: QuestradeOracle.Case, raw: String) throws {
        let destination = context(test.transactions.first!.currency)
        let result = parsePDFText(raw, context: destination)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && result.errors.isEmpty
            && result.source == "Questrade, Inc." && financial.count == test.transactions.count,
            "Questrade original preview \(test.file): \(result.errors)")
        count += 1
        try require(result.skippedItems?.isEmpty != false, "Questrade has no omitted rows")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == QuestradeOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == QuestradeOracle.unscale(original.amount, by: 100)
                && transaction.shares == QuestradeOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(QuestradeOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == (original.securityName ?? original.ticker),
                "Questrade original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == byCurrency[original.currency]
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "Questrade buy/sell counter-entry")
            } else {
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == byCurrency[original.currency]
                    && transaction.crossEntryId == nil, "Questrade standalone transaction")
            }
            count += 2
        }
        var document = PortfolioDocument()
        document.accounts = accounts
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
                    && a.exDate == b.exDate
            } && Set(read.securities.compactMap(\.isin)) == Set(document.securities.compactMap(\.isin))
            && Set(read.securities.compactMap(\.ticker)) == Set(document.securities.compactMap(\.ticker))
            && Set(read.securities.compactMap(\.wkn)) == Set(document.securities.compactMap(\.wkn)),
            "Questrade XML roundtrip \(test.file)")
        count += 1
    }

    for test in accepted {
        try check(test, raw: fixture(test.file))
    }
    let trade = try fixture("Buy02.txt")
    try reject(trade.replacingOccurrences(of: "Questrade, Inc.", with: "Andere Bank"), "issuer")
    try reject(trade.replacingOccurrences(of: "(974.50)", with: "(974.51)"), "unreconciled trade net")
    try reject(trade.replacingOccurrences(of: "(974.50) - - - -", with: "(974.50) - - - (726.43)"),
        "ambiguous USD amount in CAD activity")
    try reject(trade, "missing depot", in: ImportContext(accountId: "cad", accountCurrency: "CAD"))
    try reject(trade, "wrong cash currency", in: context("USD"))
    let conflicting = Security(id: "other", name: "Andere Anlage", currency: "USD", ticker: "VEQT")
    try reject(trade, "same ticker in different currency", in: ImportContext(accountId: "cad", portfolioId: "p",
        existingSecurities: [conflicting], accountCurrency: "CAD"))
    let deposit = "01-16-2023 01-16-2023 Contribution CONT 6263984218 - - - - 100.00 - - - -"
    let mixed = trade.replacingOccurrences(of: "Closing balance - - - - 25.50", with: deposit + "\nClosing balance - - - - 25.50")
    let mixedResult = parsePDFText(mixed, context: context("CAD"))
    try require(mixedResult.errors.isEmpty && mixedResult.transactions.count == 3 && mixedResult.securities.count == 1,
        "Questrade multiple rows")
    count += 1
    try reject(mixed.replacingOccurrences(of: "Contribution CONT", with: "Unknown CONT"), "atomic unsupported activity")
    let confirmation = try fixture("Buy08.txt")
    try reject(confirmation.replacingOccurrences(of: "Totals (3,140.14)", with: "Totals (3,140.15)"),
        "unreconciled confirmation totals", in: context("USD"))
    try reject(confirmation.replacingOccurrences(of: "Comm (USD)", with: "Comm (CAD)"),
        "conflicting confirmation currencies", in: context("USD"))
    try reject(confirmation.replacingOccurrences(of: "32.71 (3,140.14) 0.00 0.00 0.00", with: "32.71 (3,140.14) 0.00 0.00 1.00"),
        "unrepresented interest", in: context("USD"))
    let distribution = try fixture("Dividend03.txt")
    try reject(distribution.replacingOccurrences(of: "PAY 03/31/23", with: "PAY 03/30/23"), "conflicting payment date")
    print("Questrade: \(count) Prüfungen")
    return count
}

struct QuestradeCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.questrade"
  static func run() async throws -> Int { try runQuestradeChecks() }
}
