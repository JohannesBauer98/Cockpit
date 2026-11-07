import Foundation
import PortfolioCore
import PortfolioIO

private struct RobinhoodOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: RobinhoodOracle.unscale(amount, by: 100), currency: currency)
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
        let securityName: String?
        let securityCurrency: String?
        let note: String?
        let exDate: String?
        let units: [Unit]
        let failure: String?
    }

    struct Case: Decodable {
        let file: String
        let errors: [String]
        let transactions: [Row]
        let skippedItems: [String]
    }
    let cases: [Case]

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: decimal).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

func runRobinhoodChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/robinhood")
    func oracle(_ folder: URL) throws -> (RobinhoodOracle.Case, String) {
        let data = try Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))
        let goldens = try JSONDecoder().decode(RobinhoodOracle.self, from: data).cases
        guard goldens.count == 1, let test = goldens.first else {
            throw CheckFailure(description: "Missing single Robinhood reference case")
        }
        let text = String(decoding: try Data(contentsOf: folder.appendingPathComponent(test.file)), as: UTF8.self)
        return (test, text)
    }
    let account = Account(id: "a", name: "US Brokerage", currency: "USD")
    let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    var count = 0
    func compare(_ test: RobinhoodOracle.Case, _ raw: String, securityCount: Int) throws -> ImportPreview {
        let result = parsePDFText(raw, context: context)
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.source == "Robinhood Financial LLC" && result.errors.isEmpty && result.warnings.isEmpty
            && (result.skippedItems ?? []).isEmpty && result.securities.count == securityCount,
            "Robinhood original preview \(test.file): \(result.errors)")
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(financial.count == test.transactions.count, "Robinhood statement financial count \(test.file)")
        count += 2
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == RobinhoodOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == RobinhoodOracle.unscale(original.amount, by: 100)
                && transaction.shares == RobinhoodOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(RobinhoodOracle.time)
                && transaction.units == original.units.map(\.native) && security?.wkn == original.wkn
                && security?.ticker == original.ticker && security?.isin == original.isin
                && security?.name == original.securityName && security?.currency == original.securityCurrency,
                "Robinhood original row \(original.type) \(original.date) \(original.amount)")
            if let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.crossEntryId == pair && $0.ownerType == "account" }
                try require(peers.count == 1 && peers[0].ownerId == account.id && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].date == transaction.date
                    && peers[0].units.isEmpty && peers[0].shares == "0" && peers[0].securityId == transaction.securityId
                    && transaction.ownerId == portfolio.id, "Robinhood cash counter-entry \(original.date)")
            } else {
                try require(transaction.ownerType == "account" && transaction.ownerId == account.id,
                    "Robinhood cash destination \(original.date)")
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
        let originalRows = result.transactions.sorted { $0.id < $1.id }
        let readRows = read.transactions.sorted { $0.id < $1.id }
        let readSecurities = Dictionary(uniqueKeysWithValues: read.securities.map { ($0.id, $0) })
        try require(originalRows.count == readRows.count && pairs(originalRows) == pairs(readRows)
            && zip(originalRows, readRows).allSatisfy { lhs, rhs in
                lhs.id == rhs.id && lhs.ownerType == rhs.ownerType && lhs.ownerId == rhs.ownerId
                    && lhs.type == rhs.type && lhs.date == rhs.date && lhs.amount == rhs.amount
                    && lhs.currency == rhs.currency && lhs.shares == rhs.shares && lhs.securityId == rhs.securityId
                    && lhs.note == rhs.note && lhs.exDate == rhs.exDate && lhs.units == rhs.units
            } && read.securities.count == result.securities.count && result.securities.allSatisfy {
                readSecurities[$0.id]?.ticker == $0.ticker && readSecurities[$0.id]?.wkn == $0.wkn
            }, "Robinhood XML roundtrip with CUSIP, ticker and cross-entries \(test.file)")
        count += 1
        return result
    }

    let (original, statement) = try oracle(root)
    let statementResult = try compare(original, statement, securityCount: 25)
    try require(original.transactions.count == 71 && statementResult.transactions.count == 127,
        "Robinhood 56 trade pairs and 15 standalone bookings")
    count += 1

    let (probe, probeText) = try oracle(root.appendingPathComponent("probes"))
    let probeResult = try compare(probe, probeText, securityCount: 2)
    try require(probeResult.transactions.filter { $0.type == "TAXES" }.count == 3
        && probeResult.transactions.first(where: { $0.type == "DIVIDENDS" })?.amount == "10",
        "Robinhood ambiguous same-statement withholding stays separate")
    count += 1

    func rejects(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Robinhood protects \(label): \(result.errors)")
        count += 1
    }
    try rejects(statement.replacingOccurrences(of: "$32,841.74 $14,278.74", with: "$32,841.73 $14,278.74"),
        "conflicting activity totals")
    try rejects(statement.replacingOccurrences(of: "Cash Sell 01/02/2026", with: "Cash Unknown 01/02/2026"),
        "unknown activity row")
    try rejects(statement.replacingOccurrences(of: "CUSIP: 922042775", with: "CUSIP: ?22042775"),
        "invalid CUSIP")
    try rejects(statement.replacingOccurrences(of: "P/D 2026-01-02", with: "P/D 2026-01-03"),
        "conflicting dividend dates")
    try rejects(statement.replacingOccurrences(of: "help@robinhood.com", with: "help@example.test"),
        "unrecognized issuer")
    try rejects(statement, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: "USD"))
    try rejects(statement, "wrong cash currency",
        in: ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: "EUR"))
    try rejects(statement, "conflicting existing CUSIP",
        in: ImportContext(accountId: account.id, portfolioId: portfolio.id,
            existingSecurities: [Security(id: "different", name: "VEU", currency: "USD", wkn: "000000001", ticker: "VEU")],
            accountCurrency: "USD"))

    let files = [
        PDFImportInput(id: "first", filename: original.file, text: statement),
        PDFImportInput(id: "second", filename: original.file, text: statement),
    ]
    let batch = parsePDFBatch(files, context: context)
    let result = assembleImportBatch(batch, including: ["second"])
    try require(batch.files.count == 2 && batch.securities.count == 25 && result.preview.errors.isEmpty
        && result.preview.securities.count == 25 && result.preview.transactions.count == 127
        && result.transactionFileIds.values.allSatisfy { $0 == "second" },
        "Robinhood shared security cache and file provenance")
    count += 1
    print("Robinhood: \(count) Prüfungen")
    return count
}

struct RobinhoodCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.robinhood"
  static func run() async throws -> Int { try runRobinhoodChecks() }
}
