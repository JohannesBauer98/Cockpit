import Foundation
import PortfolioCore
import PortfolioIO

private struct Bank99Oracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: Bank99Oracle.money(amount), currency: currency)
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

    static func money(_ cents: String) -> String {
        let number = Decimal(string: cents, locale: Locale(identifier: "en_US_POSIX"))! / 100
        return NSDecimalNumber(decimal: number).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

func runBank99Checks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/bank99")
    let account = Account(id: "a", name: "Verrechnung", currency: "EUR")
    let context = ImportContext(accountId: account.id, accountCurrency: account.currency)
    var count = 0
    func fixture(_ name: String, folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ folder: URL) throws -> [Bank99Oracle.Case] {
        try JSONDecoder().decode(Bank99Oracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))).cases
    }

    for (folder, expectedFiles) in [(root, 2), (root.appendingPathComponent("probes"), 1)] {
        let cases = try oracle(folder)
        try require(cases.count == expectedFiles, "bank99 original inventory")
        count += 1
        for test in cases {
            let result = try parsePDFText(fixture(test.file, folder: folder), context: context)
            try require(test.errors.isEmpty && test.skippedItems.isEmpty
                && result.errors.isEmpty && result.warnings.isEmpty && (result.skippedItems ?? []).isEmpty
                && result.source == "bank99 AG" && result.securities.isEmpty
                && result.transactions.count == test.transactions.count,
                "bank99 original preview \(test.file): \(result.errors)")
            count += 1
            for (transaction, original) in zip(result.transactions, test.transactions) {
                try require(original.failure == nil && transaction.type == original.type
                    && transaction.date == Bank99Oracle.time(original.date) && transaction.currency == original.currency
                    && transaction.amount == Bank99Oracle.money(original.amount) && transaction.shares == original.shares
                    && transaction.note == original.note && transaction.exDate == original.exDate.map(Bank99Oracle.time)
                    && transaction.units == original.units.map(\.native) && transaction.securityId == nil
                    && transaction.ownerType == "account" && transaction.ownerId == account.id
                    && transaction.crossEntryId == nil,
                    "bank99 original row \(test.file) \(original.date) \(original.amount)")
                count += 1
            }
            var document = PortfolioDocument()
            document.accounts = [account]
            document.transactions = result.transactions
            let read = try parsePortfolioXML(exportPortfolioXML(document))
            try require(read.transactions.count == result.transactions.count
                && zip(read.transactions.sorted { $0.id < $1.id }, result.transactions.sorted { $0.id < $1.id }).allSatisfy {
                    $0.id == $1.id && $0.type == $1.type && $0.ownerType == $1.ownerType && $0.ownerId == $1.ownerId
                        && $0.date == $1.date && $0.amount == $1.amount && $0.currency == $1.currency
                        && $0.note == $1.note && $0.units == $1.units
                }, "bank99 XML roundtrip \(test.file)")
            count += 1
        }
    }
    let original = try fixture("Kontoauszug02.txt")
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "bank99 protects \(label): \(result.errors)")
        count += 1
    }
    try reject(original.replacingOccurrences(of: "bank99 AG", with: "Fremde Bank AG"), "issuer")
    try reject(original.replacingOccurrences(of: "Datum Buchungstext Wert Betrag", with: "Unbekannte Tabelle"),
        "unknown table header")
    try reject(original.replacingOccurrences(of: "Habenzinsen                          206,94", with: "Habenzinsen 206,95"),
        "contradictory interest amount")
    try reject(original.replacingOccurrences(of: "KESt                                  51,89-", with: "KESt 51,89"),
        "ambiguous tax direction")
    try reject(original.replacingOccurrences(of: "Summe der Gutschriften 7.745,07", with: "Summe der Gutschriften 7.745,08"),
        "contradictory credit total")
    try reject(original.replacingOccurrences(of: "Neuer Saldo zu Ihren Gunsten 0,00", with: "Neuer Saldo zu Ihren Gunsten 1,00"),
        "contradictory end balance")
    try reject(original.replacingOccurrences(of: "19.06 Realisat 19.06", with: "30.02 Realisat 19.06"), "invalid booking date")
    try reject(original, "incorrect account currency", in: ImportContext(accountId: account.id, accountCurrency: "USD"))
    print("bank99: \(count) Prüfungen")
    return count
}

struct Bank99CheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.bank99"
  static func run() async throws -> Int { try runBank99Checks() }
}
