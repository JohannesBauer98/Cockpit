import Foundation
import PortfolioCore
import PortfolioIO

func runETradeChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Fixture: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                }
                let type: String
                let date: String
                let amount: String
                let shares: String
                let currency: String
                let note: String?
                let securityName: String?
                let securityCurrency: String?
                let isin: String?
                let wkn: String?
                let failure: String?
                let units: [Unit]
            }
            let file: String
            let transactions: [Row]
            let errors: [String]
        }
        let cases: [Fixture]
    }

    let directory = CheckPaths.repository
        .appendingPathComponent("reference/etrade")
    func oracle(_ filename: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(filename)))
    }
    func text(_ filename: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(filename)), as: UTF8.self)
    }
    let original = try oracle("original.pp-0.90.0.json")
    let fee = try oracle("synthetic-sell-fee.pp-0.90.0.json")
    let account = Account(id: "cash", name: "USD", currency: "USD")
    let depot = Portfolio(id: "depot", name: "E*TRADE", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: "USD")
    let locale = Locale(identifier: "en_US_POSIX")
    func value(_ raw: String, factor: Decimal = 1) -> Decimal? {
        Decimal(string: raw, locale: locale).map { $0 * factor }
    }
    try require(
        original.cases.map(\.file) == ["Buy01.txt", "Release01.txt", "Sell01.txt"]
            && fee.cases.map(\.file) == ["synthetic-sell-fee.txt"],
        "E*TRADE: Originalinventar und synthetischer Gebührenbeleg")
    var count = 1
    for fixture in original.cases + fee.cases {
        let result = try parsePDFText(text(fixture.file), context: context)
        let rows = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(
            result.source == "E*TRADE Securities LLC" && fixture.errors.isEmpty && result.errors.isEmpty
                && result.warnings.isEmpty && result.securities.count == 1
                && (result.skippedItems ?? []).isEmpty && rows.count == fixture.transactions.count,
            "E*TRADE: Originalbeleg \(fixture.file): \(result.errors)")
        count += 1
        let ticker = ["Buy01.txt": "NXPI", "Release01.txt": "XCWE"][fixture.file]
        try require(result.securities[0].ticker == ticker, "E*TRADE: Original-Ticker \(fixture.file)")
        count += 1
        for (actual, expected) in zip(rows, fixture.transactions) {
            let security = result.securities.first { $0.id == actual.securityId }
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            let units = zip(actual.units, expected.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency
                    && value($0.amount, factor: 100) == value($1.amount)
                    && $0.forexAmount == nil && $0.forexCurrency == nil && $0.exchangeRate == nil
            }
            try require(
                expected.failure == nil && actual.type == expected.type && actual.date == date
                    && actual.currency == expected.currency && value(actual.amount, factor: 100) == value(expected.amount)
                    && value(actual.shares, factor: 100_000_000) == value(expected.shares)
                    && actual.note == expected.note && actual.exDate == nil
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency
                    && security?.isin == expected.isin && security?.wkn == expected.wkn
                    && actual.units.count == expected.units.count && units,
                "E*TRADE: Originalbuchung \(fixture.file) \(expected.type)")
            count += 1
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = result.transactions.first { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(
                    actual.crossEntryId != nil && cash?.ownerId == account.id && actual.ownerId == depot.id
                        && cash?.type == actual.type && cash?.date == actual.date
                        && cash?.amount == actual.amount && cash?.securityId == actual.securityId
                        && cash?.shares == "0" && cash?.units.isEmpty == true,
                    "E*TRADE: Gemeinsame Depot-/Kontobuchung \(fixture.file)")
            } else {
                let owner = actual.type == "DELIVERY_INBOUND" ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil,
                            "E*TRADE: Einlieferung und Steuerentnahme bleiben getrennt")
            }
            count += 1
        }
        let document = PortfolioDocument(
            baseCurrency: "USD", securities: result.securities, accounts: [account], portfolios: [depot],
            transactions: result.transactions)
        let parsed = try parsePortfolioXML(exportPortfolioXML(document))
        let byID = Dictionary(uniqueKeysWithValues: parsed.transactions.map { ($0.id, $0) })
        let pairs = Dictionary(grouping: parsed.transactions.filter { $0.crossEntryId != nil }, by: \.crossEntryId)
        try require(
            parsed.securities.count == 1 && parsed.securities[0].ticker == ticker
                && byID.count == result.transactions.count && pairs.count == 1
                && pairs.values.allSatisfy { $0.count == 2 }
                && result.transactions.allSatisfy { before in
                    guard let after = byID[before.id] else { return false }
                    return after.ownerId == before.ownerId && after.securityId == before.securityId
                        && after.type == before.type && after.date == before.date
                        && value(after.amount) == value(before.amount) && value(after.shares) == value(before.shares)
                        && after.note == before.note && after.units == before.units
                }, "E*TRADE: XML-Rundlauf \(fixture.file)")
        count += 1
    }

    let buy = try text("Buy01.txt")
    let sell = try text("Sell01.txt")
    let release = try text("Release01.txt")
    for (input, before, after) in [
        (buy, "($959.31) Purchase Value", "($959.32) Purchase Value"),
        (buy, "Amount Refunded ($0.04)", "Amount Refunded ($0.05)"),
        (sell, "Net Amount $24,902.94", "Net Amount $25,000.00"),
        (release, "Shares Issued 16.4810", "Shares Issued 16.4800"),
        (release, "Total Due Participant $0.00", "Total Due Participant $1.00"),
        (release, "Tax Details in Local Currency", "Unbekannter zweiter Beleg"),
    ] {
        try require(input.contains(before), "E*TRADE: Mutationsgrundlage")
        let rejected = parsePDFText(input.replacingOccurrences(of: before, with: after), context: context)
        try require(
            rejected.errors.count == 1 && rejected.transactions.isEmpty && rejected.securities.isEmpty,
            "E*TRADE: Widersprüchliche Angaben sperren die gesamte Abrechnung")
        count += 2
    }
    var wrong = context
    wrong.accountCurrency = "EUR"
    let mismatch = parsePDFText(buy, context: wrong)
    let double = parsePDFText(release + "\n" + release, context: context)
    try require(
        [mismatch, double].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "E*TRADE: Falsches Konto oder zusammengefügte Abrechnungen")
    count += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "release", filename: "Freigabe.pdf", text: release),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: sell.replacingOccurrences(of: "Transaction Type: Sold", with: "Transaction Type: Unknown")),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["release", "bad"])
    let chosen = assembleImportBatch(batch, including: ["release"])
    try require(
        both.preview.errors.count == 1 && chosen.preview.errors.isEmpty && chosen.preview.transactions.count == 4
            && Set(chosen.transactionFileIds.values) == ["release"],
        "E*TRADE: Stapel erhält Einlieferung, Verkaufspaar und Steuerentnahme")
    return count + 1
}

struct ETradeCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.etrade"
  static func run() async throws -> Int { try runETradeChecks() }
}
