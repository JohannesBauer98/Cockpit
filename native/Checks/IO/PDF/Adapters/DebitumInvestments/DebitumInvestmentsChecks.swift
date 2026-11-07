import Foundation
import PortfolioCore
import PortfolioIO

private struct DebitumOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: DebitumOracle.money(amount), currency: currency)
        }
    }

    struct Row: Decodable {
        let type: String
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let note: String?
        let exDate: String?
        let failure: String?
        let units: [Unit]
    }

    struct Skip: Decodable {
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let reason: String
    }

    struct Case: Decodable {
        let file: String
        let transactions: [Row]
        let skippedItems: [Skip]
        let errors: [String]
    }
    let cases: [Case]

    static func money(_ cents: String) -> String {
        let decimal = Decimal(string: cents, locale: Locale(identifier: "en_US_POSIX"))! / 100
        return NSDecimalNumber(decimal: decimal).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

func runDebitumInvestmentsChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/debituminvestments")
    let account = Account(id: "a", name: "Verrechnung", currency: "EUR")
    let context = ImportContext(accountId: account.id, accountCurrency: account.currency)
    var count = 0
    func fixture(_ name: String, folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ folder: URL) throws -> [DebitumOracle.Case] {
        try JSONDecoder().decode(DebitumOracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))).cases
    }
    for (folder, expectedFiles) in [(root, 2), (root.appendingPathComponent("probes"), 2)] {
        let cases = try oracle(folder)
        try require(cases.count == expectedFiles, "Debitum original case inventory")
        count += 1
        for test in cases {
            let result = try parsePDFText(fixture(test.file, folder: folder), context: context)
            let skipped = result.skippedItems ?? []
            try require(test.errors.isEmpty && result.errors.isEmpty && result.source == "Debitum Investments"
                && result.securities.isEmpty && result.transactions.count == test.transactions.count
                && skipped.count == test.skippedItems.count,
                "Debitum original preview counts \(test.file): \(result.errors)")
            count += 1
            for (transaction, original) in zip(result.transactions, test.transactions) {
                try require(original.failure == nil && transaction.type == original.type
                    && transaction.date == DebitumOracle.time(original.date) && transaction.currency == original.currency
                    && transaction.amount == DebitumOracle.money(original.amount) && transaction.shares == original.shares
                    && transaction.note == original.note && transaction.exDate == original.exDate.map(DebitumOracle.time)
                    && transaction.units == original.units.map(\.native)
                    && transaction.securityId == nil && transaction.ownerType == "account"
                    && transaction.ownerId == account.id && transaction.crossEntryId == nil,
                    "Debitum original financial row \(test.file) \(original.type)")
                count += 1
            }
            for (skip, original) in zip(skipped, test.skippedItems) {
                try require(skip.date == DebitumOracle.time(original.date) && skip.amount == DebitumOracle.money(original.amount)
                    && skip.currency == original.currency && skip.shares == original.shares && skip.reason == original.reason,
                    "Debitum original skipped item \(test.file)")
                count += 1
            }
            switch test.file {
            case "AccountStatement01.txt":
                try require(result.warnings.contains { $0.contains("Anlagebeträge und Tilgungen") },
                    "Debitum warns about excluded investment principal")
            case "AccountStatement02.txt":
                try require(result.warnings.contains { $0.contains("0.02 EUR") },
                    "Debitum warns about the published two-cent balance discrepancy")
            default:
                try require(result.warnings.allSatisfy { $0.contains("übersprungen") },
                    "Debitum balanced synthetic statement has only zero-row notes")
            }
            count += 1

            var document = PortfolioDocument()
            document.accounts = [account]
            document.transactions = result.transactions
            let reread = try parsePortfolioXML(exportPortfolioXML(document))
            try require(reread.transactions.count == result.transactions.count
                && zip(reread.transactions.sorted { $0.id < $1.id }, result.transactions.sorted { $0.id < $1.id }).allSatisfy {
                    $0.id == $1.id && $0.type == $1.type && $0.ownerId == $1.ownerId
                        && $0.date == $1.date && $0.amount == $1.amount && $0.currency == $1.currency && $0.units == $1.units
                }, "Debitum XML roundtrip \(test.file)")
            count += 1
        }
    }

    let original = try fixture("AccountStatement01.txt")
    func reject(_ text: String, _ label: String, in target: ImportContext? = nil) throws {
        let result = parsePDFText(text, context: target ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty
            && (result.skippedItems ?? []).isEmpty, "Debitum rejects \(label): \(result.errors)")
        count += 1
    }
    try reject(original.replacingOccurrences(of: "https://debitum.investments", with: "https://example.test"), "issuer")
    try reject(original.replacingOccurrences(of: "2025-11-01", with: "2025-12-01"), "reversed report interval")
    try reject(original.replacingOccurrences(of: "305.85", with: "305.90"), "material balance mismatch")
    try reject(original.replacingOccurrences(of: "Income tax withheld -1.38", with: "Income tax withheld 1.38"),
        "positive withholding row")
    try reject(original.replacingOccurrences(of: "Income tax withheld -1.38", with: "Income tax withheld -41.38"),
        "tax above gross income")
    try reject(original.replacingOccurrences(of: "Paid penalty** 0.0", with: "Paid penalty** 0.5"),
        "unhandled paid penalty")
    try reject(original.replacingOccurrences(of: "DEPOSITS during reporting period: 4170.0",
        with: "DEPOSITS during reporting period: 4170.0\nDEPOSITS during reporting period: 1.0"),
        "duplicate deposit total")
    try reject(original, "wrong account currency", in: ImportContext(accountId: account.id, accountCurrency: "USD"))
    try reject(original, "missing account", in: ImportContext(accountId: "", accountCurrency: "EUR"))
    print("Debitum Investments: \(count) Prüfungen")
    return count
}

struct DebitumInvestmentsCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.debituminvestments"
  static func run() async throws -> Int { try runDebitumInvestmentsChecks() }
}
