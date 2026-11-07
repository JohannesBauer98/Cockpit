import Foundation
import PortfolioCore
import PortfolioIO

func runNIBCBankChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Fixture: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                    let forexCurrency: String?
                    let forexAmount: String?
                    let exchangeRate: String?
                }
                let type: String
                let date: String
                let amount: String
                let currency: String
                let shares: String
                let note: String?
                let exDate: String?
                let isin: String?
                let wkn: String?
                let securityName: String?
                let securityCurrency: String?
                let units: [Unit]
                let failure: String?
            }
            let file: String
            let transactions: [Row]
            let errors: [String]
        }
        let cases: [Fixture]
    }
    let directory = CheckPaths.repository
        .appendingPathComponent("reference/nibcbank")
    func oracle(_ file: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(file)))
    }
    func input(_ file: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
    }
    let original = try oracle("original.pp-0.90.0.json")
    let existingOriginal = try oracle("existing-eur.pp-0.90.0.json")
    let sale = try oracle("synthetic-sale.pp-0.90.0.json")
    let account = Account(id: "cash", name: "Konto", currency: "EUR")
    let depot = Portfolio(id: "depot", name: "Depot", referenceAccountId: account.id)
    let base = ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: "EUR")
    let existing = Security(id: "existing", name: "Existing reference security", currency: "EUR", isin: "IE00B3RBWM25")
    var seeded = base
    seeded.existingSecurities = [existing]
    let locale = Locale(identifier: "en_US_POSIX")
    func scaled(_ amount: String?, by factor: Decimal) -> Decimal? {
        amount.flatMap { Decimal(string: $0, locale: locale) }.map { $0 * factor }
    }
    func date(_ value: String?) -> String? { value.map { $0.count == 16 ? $0 + ":00" : $0 } }

    try require(
        original.cases.map(\.file).sorted() == ["Dividende01.txt", "Kauf01.txt"]
            && existingOriginal.cases.map(\.file) == ["Dividende01.txt"]
            && sale.cases.map(\.file) == ["synthetic-sale.txt"],
        "NIBC Direct: Originalinventar und getrennte Vergleichsvarianten")
    var count = 1
    for (report, context) in [(original, base), (existingOriginal, seeded), (sale, base)] {
        for fixture in report.cases {
            let preview = try parsePDFText(input(fixture.file), context: context)
            let entries = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(
                preview.source == "NIBC Bank N.V." && preview.errors.isEmpty && fixture.errors.isEmpty
                    && preview.warnings.isEmpty && (preview.skippedItems ?? []).isEmpty
                    && fixture.transactions.count == 1 && entries.count == 1,
                "NIBC Direct: Originalbeleg \(fixture.file): \(preview.errors)")
            count += 1
            let actual = entries[0], expected = fixture.transactions[0]
            let securities = context.existingSecurities + preview.securities
            let security = securities.first { $0.id == actual.securityId }
            let orderedUnits = zip(actual.units, expected.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency
                    && scaled($0.amount, by: 100) == scaled($1.amount, by: 1)
                    && $0.forexCurrency == $1.forexCurrency
                    && scaled($0.forexAmount, by: 100) == scaled($1.forexAmount, by: 1)
                    && scaled($0.exchangeRate, by: 1) == scaled($1.exchangeRate, by: 1)
            }
            try require(
                expected.failure == nil && actual.type == expected.type && actual.date == date(expected.date)
                    && actual.currency == expected.currency && scaled(actual.amount, by: 100) == scaled(expected.amount, by: 1)
                    && scaled(actual.shares, by: 100_000_000) == scaled(expected.shares, by: 1)
                    && actual.note == expected.note && actual.exDate == date(expected.exDate)
                    && security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency
                    && actual.units.count == expected.units.count && orderedUnits,
                "NIBC Direct: Originalwerte und geordnete Betragskomponenten \(fixture.file)")
            count += 1
            let needsPair = ["BUY", "SELL"].contains(actual.type)
            if needsPair {
                let cash = preview.transactions.first { $0.ownerType == "account" }
                try require(
                    preview.transactions.count == 2 && actual.crossEntryId != nil
                        && cash?.crossEntryId == actual.crossEntryId && cash?.ownerId == account.id
                        && cash?.type == actual.type && cash?.amount == actual.amount && cash?.note == actual.note
                        && cash?.shares == "0" && cash?.units.isEmpty == true,
                    "NIBC Direct: Gemeinsame Konto-/Depotbuchung \(fixture.file)")
            } else {
                try require(preview.transactions.count == 1 && actual.ownerId == account.id && actual.crossEntryId == nil,
                            "NIBC Direct: Ausschüttung bleibt Kontobuchung \(fixture.file)")
            }
            count += 1
            let document = PortfolioDocument(
                securities: securities, accounts: [account], portfolios: [depot], transactions: preview.transactions)
            let reread = try parsePortfolioXML(exportPortfolioXML(document))
            let byID = Dictionary(uniqueKeysWithValues: reread.transactions.map { ($0.id, $0) })
            try require(
                byID.count == preview.transactions.count && preview.transactions.allSatisfy { entry in
                    guard let next = byID[entry.id] else { return false }
                    return next.securityId == entry.securityId && next.date == entry.date && next.type == entry.type
                        && next.ownerId == entry.ownerId && scaled(next.amount, by: 100) == scaled(entry.amount, by: 100)
                        && next.units == entry.units && next.note == entry.note && next.exDate == entry.exDate
                } && (!needsPair || Set(reread.transactions.compactMap(\.crossEntryId)).count == 1),
                "NIBC Direct: XML-Rundlauf \(fixture.file)")
            count += 1
        }
    }

    let trade = try input("Kauf01.txt")
    let dividend = try input("Dividende01.txt")
    for (text, before, after) in [
        (trade, "1.042,34- EUR", "1.042,35- EUR"),
        (trade, "Provision 12,34- EUR", "Provision 12,34- USD"),
        (trade, "Provision 12,34- EUR", "Provision 12,34- EUR\nProvision 12,34- EUR"),
        (trade, "Ausmachender Betrag", "Steuerliche Ausgleichrechnung\nAusmachender Betrag"),
        (dividend, "1,1227", "1,2227"),
        (dividend, "29,73 USD", "29,73 CHF"),
        (dividend, "Ex-Tag 12.12.2019", "Ex-Tag 32.12.2019"),
    ] {
        try require(text.contains(before), "NIBC Direct: Mutationsgrundlage")
        let failed = parsePDFText(text.replacingOccurrences(of: before, with: after), context: base)
        try require(
            failed.source == "NIBC Bank N.V." && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "NIBC Direct: Widersprüchliche Beträge oder Metadaten sperren den ganzen Beleg")
        count += 2
    }
    let batch = parsePDFBatch([
        PDFImportInput(id: "trade", filename: "Kauf.pdf", text: trade),
        PDFImportInput(id: "dividend", filename: "Ausschüttung.pdf", text: dividend),
    ], context: base)
    let selection = assembleImportBatch(batch, including: ["trade", "dividend"])
    let selectedDividend = selection.preview.transactions.first { $0.type == "DIVIDENDS" }
    try require(
        selection.preview.errors.isEmpty && selection.preview.transactions.count == 3
            && selection.preview.securities.count == 1 && selection.preview.securities[0].currency == "EUR"
            && selectedDividend?.securityId == selection.preview.securities[0].id
            && selectedDividend?.units.map(\.type) == ["TAX", "TAX", "TAX"],
        "NIBC Direct: Stapel nutzt bestehendes EUR-Wertpapier wie PP")
    count += 1
    return count
}

struct NIBCBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.nibcbank"
  static func run() async throws -> Int { try runNIBCBankChecks() }
}
