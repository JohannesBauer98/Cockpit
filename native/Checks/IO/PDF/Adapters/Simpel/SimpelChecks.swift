import Foundation
import PortfolioCore
import PortfolioIO

private struct SimpelOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: SimpelOracle.unscale(amount, by: 100), currency: currency)
        }
    }

    struct Row: Decodable {
        let type: String
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let isin: String
        let wkn: String?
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

func runSimpelChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/simpel")
    let account = Account(id: "a", name: "Verrechnung", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    var count = 0
    func fixture(_ name: String, folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ folder: URL) throws -> [SimpelOracle.Case] {
        try JSONDecoder().decode(SimpelOracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))).cases
    }

    for (folder, expectedFiles) in [(root, 4), (root.appendingPathComponent("probes"), 1)] {
        let cases = try oracle(folder)
        try require(cases.count == expectedFiles, "Simpel original inventory")
        count += 1
        for test in cases {
            let result = try parsePDFText(fixture(test.file, folder: folder), context: context)
            try require(test.errors.isEmpty && test.skippedItems.isEmpty && test.transactions.count == 1
                && result.errors.isEmpty && result.warnings.isEmpty && (result.skippedItems ?? []).isEmpty
                && result.source == "Simpel S.A." && result.securities.count == 1,
                "Simpel original preview \(test.file): \(result.errors)")
            let original = test.transactions[0]
            let security = result.securities[0]
            let transaction = result.transactions.first { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(original.failure == nil && transaction?.type == original.type
                && transaction?.date == SimpelOracle.time(original.date) && transaction?.currency == original.currency
                && transaction?.amount == SimpelOracle.unscale(original.amount, by: 100)
                && transaction?.shares == SimpelOracle.unscale(original.shares, by: 100_000_000)
                && transaction?.note == original.note && transaction?.exDate == original.exDate.map(SimpelOracle.time)
                && transaction?.units == original.units.map(\.native) && transaction?.securityId == security.id
                && security.isin == original.isin && security.wkn == original.wkn
                && security.currency == original.securityCurrency && security.name == original.securityName,
                "Simpel original amount, shares, metadata and units \(test.file)")
            if original.type == "DIVIDENDS" {
                try require(result.transactions.count == 1 && transaction?.ownerId == account.id
                    && transaction?.ownerType == "account" && transaction?.crossEntryId == nil,
                    "Simpel standalone dividend")
            } else {
                let peer = result.transactions.first { $0.ownerType == "account" }
                try require(result.transactions.count == 2 && transaction?.ownerId == portfolio.id
                    && transaction?.crossEntryId != nil && peer?.crossEntryId == transaction?.crossEntryId
                    && peer?.ownerId == account.id && peer?.type == transaction?.type && peer?.amount == transaction?.amount
                    && peer?.date == transaction?.date && peer?.note == transaction?.note && peer?.units == []
                    && peer?.shares == "0" && peer?.securityId == transaction?.securityId,
                    "Simpel trade pair")
            }

            var document = PortfolioDocument()
            document.accounts = [account]
            document.portfolios = [portfolio]
            document.securities = result.securities
            document.transactions = result.transactions
            let read = try parsePortfolioXML(exportPortfolioXML(document))
            let before = result.transactions.sorted { $0.id < $1.id }
            let after = read.transactions.sorted { $0.id < $1.id }
            func pairs(_ rows: [Transaction]) -> Set<Set<String>> {
                Set(Dictionary(grouping: rows.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
                    .values.map { Set($0.map(\.id)) })
            }
            try require(before.count == after.count && pairs(before) == pairs(after)
                && zip(before, after).allSatisfy { a, b in
                    a.id == b.id && a.ownerId == b.ownerId && a.ownerType == b.ownerType
                        && a.type == b.type && a.date == b.date && a.amount == b.amount && a.currency == b.currency
                        && a.shares == b.shares && a.securityId == b.securityId && a.note == b.note && a.units == b.units
                } && read.securities.count == 1 && read.securities.first?.isin == original.isin,
                "Simpel XML roundtrip \(test.file)")
            count += 4
        }
    }

    let dividend = try fixture("Dividende01.txt")
    let purchase = try fixture("Kauf01.txt")
    let sale = try fixture("Verkauf01.txt")
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Simpel protects \(label): \(result.errors)")
        count += 1
    }
    try reject(dividend.replacingOccurrences(of: "Simpel S.A.", with: "Andere Bank"), "issuer")
    try reject(dividend.replacingOccurrences(of: "Ausschüttung je Anteil: 2.71", with: "Ausschüttung je Anteil: 0.00"),
        "zero divisor")
    try reject(dividend.replacingOccurrences(of: "13.30", with: "13.31"), "contradictory dividend net")
    try reject(purchase.replacingOccurrences(of: "0.071", with: "0.100"), "conflicting share count")
    try reject(sale.replacingOccurrences(of: "31.61 €", with: "31.62 €"), "contradictory sale tax")
    try reject(sale.replacingOccurrences(of: "Provision: 0,00%", with: "Provision: 1,00%"), "unsupported commission")
    try reject(sale, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try reject(dividend, "incorrect cash currency", in: ImportContext(accountId: account.id, accountCurrency: "USD"))
    try reject(dividend, "contradictory security currency", in: ImportContext(accountId: account.id,
        existingSecurities: [Security(id: "usd", name: "Beispiel", currency: "USD", isin: "AT0000A1Z882")],
        accountCurrency: "EUR"))
    print("Simpel: \(count) Prüfungen")
    return count
}

struct SimpelCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.simpel"
  static func run() async throws -> Int { try runSimpelChecks() }
}
