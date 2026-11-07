import Foundation
import PortfolioCore
import PortfolioIO

private struct RaisinOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: RaisinOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { RaisinOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { RaisinOracle.unscale($0, by: 1) })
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
        let failure: String?
        let units: [Unit]
    }

    struct Skip: Decodable {
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let isin: String
        let reason: String
    }

    struct Case: Decodable {
        let file: String
        let errors: [String]
        let transactions: [Row]
        let skippedItems: [Skip]
    }
    let cases: [Case]

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let number = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: number).stringValue
    }

    static func time(_ value: String) -> String { value.count == 16 ? value + ":00" : value }
}

func runRaisinBankChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/raisinbankag")
    func oracle(_ base: URL) throws -> [RaisinOracle.Case] {
        try JSONDecoder().decode(RaisinOracle.self,
            from: Data(contentsOf: base.appendingPathComponent("original.pp-0.90.0.json"))).cases
    }
    func fixture(_ name: String, at base: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (base ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    let cases = try oracle(root)
    let account = Account(id: "a", name: "Verrechnung", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    try require(cases.count == 7 && Set(cases.map(\.file)).count == 7, "Raisin original corpus completeness")
    var count = 1
    for test in cases {
        let result = try parsePDFText(fixture(test.file), context: context)
        try require(test.errors.isEmpty && test.skippedItems.isEmpty && result.errors.isEmpty
            && (result.skippedItems ?? []).isEmpty && result.source == "Raisin Bank AG"
            && test.transactions.count == 1 && result.securities.count == 1,
            "Raisin original preview \(test.file): \(result.errors)")
        let original = test.transactions[0]
        let transaction = result.transactions.first { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let security = result.securities[0]
        try require(original.failure == nil && transaction?.type == original.type
            && transaction?.date == RaisinOracle.time(original.date)
            && transaction?.currency == original.currency
            && transaction?.amount == RaisinOracle.unscale(original.amount, by: 100)
            && transaction?.shares == RaisinOracle.unscale(original.shares, by: 100_000_000)
            && transaction?.note == original.note && transaction?.exDate == original.exDate.map(RaisinOracle.time)
            && transaction?.units == original.units.map(\.native)
            && transaction?.securityId == security.id && security.isin == original.isin
            && security.wkn == original.wkn && security.name == original.securityName
            && security.currency == original.securityCurrency,
            "Raisin original booking, units and security \(test.file): \(String(describing: transaction))")
        if original.type == "BUY" || original.type == "SELL" {
            let counterpart = result.transactions.first { $0.ownerType == "account" }
            try require(result.transactions.count == 2 && transaction?.ownerId == portfolio.id
                && transaction?.crossEntryId != nil && counterpart?.crossEntryId == transaction?.crossEntryId
                && counterpart?.ownerId == account.id && counterpart?.amount == transaction?.amount
                && counterpart?.date == transaction?.date && counterpart?.note == transaction?.note
                && counterpart?.securityId == security.id && counterpart?.units == [] && counterpart?.shares == "0",
                "Raisin verified portfolio/cash pair \(test.file)")
        } else {
            try require(result.transactions.count == 1 && transaction?.ownerType == "account"
                && transaction?.ownerId == account.id && transaction?.crossEntryId == nil,
                "Raisin direct account booking \(test.file)")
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
        try require(before.count == after.count && pairs(before) == pairs(after) && zip(before, after).allSatisfy { a, b in
            a.id == b.id && a.ownerType == b.ownerType && a.ownerId == b.ownerId && a.type == b.type
                && a.date == b.date && a.amount == b.amount && a.currency == b.currency && a.shares == b.shares
                && a.securityId == b.securityId && a.note == b.note && a.exDate == b.exDate && a.units == b.units
        }, "Raisin XML roundtrip \(test.file)")
        count += 4
    }

    let probes = root.appendingPathComponent("probes")
    let zero = try oracle(probes)[0]
    let result = try parsePDFText(fixture(zero.file, at: probes), context: context)
    let skip = result.skippedItems?.first
    let expected = zero.skippedItems.first
    try require(zero.errors.isEmpty && zero.transactions.isEmpty && zero.skippedItems.count == 1
        && result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty
        && result.skippedItems?.count == 1 && !result.warnings.isEmpty
        && skip?.isin == expected?.isin && skip?.currency == expected?.currency && skip?.reason == expected?.reason
        && skip?.date == expected.map { RaisinOracle.time($0.date) }
        && skip?.shares == expected.map { RaisinOracle.unscale($0.shares, by: 100_000_000) }
        && skip?.amount == expected.map { RaisinOracle.unscale($0.amount, by: 100) },
        "Raisin zero advance tax skip exactly matches the original")
    count += 1

    let buy = try fixture("Kauf01.txt")
    let sale = try fixture("Verkauf01.txt")
    let div = try fixture("Dividende02.txt")
    let tax = try fixture("Vorabpauschale02.txt")
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty
            && (result.skippedItems ?? []).isEmpty, "Raisin rejects \(label): \(result.errors)")
        count += 1
    }
    try reject(buy.replacingOccurrences(of: "Ihren Lasten", with: "Ihren Gunsten"), "wrong settlement direction")
    try reject(sale.replacingOccurrences(of: "0,88 EUR", with: "0,86 EUR"), "conflicting settlement")
    try reject(div.replacingOccurrences(of: "1,0704 EUR/USD", with: "1,0704 USD/EUR"), "reversed FX")
    try reject(div.replacingOccurrences(of: "Kapitalertragsteuer: 0,51 EUR",
        with: "Kapitalertragsteuer: 0,51 EUR\nKapitalertragsteuer: 0,51 EUR"), "duplicate tax alias")
    try reject(tax.replacingOccurrences(of: "Betrag -11,65 EUR", with: "Betrag -11,64 EUR"), "conflicting tax components")
    try reject(buy, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try reject(buy, "incorrect target currency", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(div, "wrong existing security currency", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, existingSecurities: [Security(id: "existing", name: "Alt",
            currency: "EUR", isin: "IE00B3VVMM84")], accountCurrency: "EUR"))
    try reject(buy.replacingOccurrences(of: "Raisin Bank AG", with: "Fremde Bank AG"), "missing original issuer")
    print("Raisin Bank: \(count) Prüfungen")
    return count
}

struct RaisinBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.raisinbank"
  static func run() async throws -> Int { try runRaisinBankChecks() }
}
