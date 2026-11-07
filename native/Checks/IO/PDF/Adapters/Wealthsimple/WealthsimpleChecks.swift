import Foundation
import PortfolioCore
import PortfolioIO

func runWealthsimpleChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Fixture: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                    let forexCurrency: String?
                }
                let type: String
                let date: String
                let currency: String
                let amount: String
                let shares: String
                let note: String?
                let exDate: String?
                let securityName: String?
                let securityCurrency: String?
                let isin: String?
                let wkn: String?
                let failure: String?
                let units: [Unit]
            }
            let file: String
            let errors: [String]
            let transactions: [Row]
        }
        let cases: [Fixture]
    }
    let directory = CheckPaths.repository
        .appendingPathComponent("reference/wealthsimpleInvestmentsInc")
    func oracle(_ filename: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(filename)))
    }
    func input(_ filename: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(filename)), as: UTF8.self)
    }
    let original = try oracle("original.pp-0.90.0.json")
    let resolved = try oracle("synthetic-ticker.pp-0.90.0.json")
    let account = Account(id: "cad", name: "Wealthsimple CAD", currency: "CAD")
    let depot = Portfolio(id: "depot", name: "Wealthsimple", referenceAccountId: account.id)
    let context = ImportContext(
        accountId: account.id, portfolioId: depot.id, baseCurrency: "CAD", accountCurrency: "CAD")
    let locale = Locale(identifier: "en_US_POSIX")
    func scaled(_ value: String, by factor: Decimal = 1) -> Decimal? {
        Decimal(string: value, locale: locale).map { $0 * factor }
    }
    try require(
        original.cases.map(\.file) == ["DepotStatement01.txt", "DepotStatement02.txt"]
            && resolved.cases.map(\.file) == ["synthetic-ticker-01.txt", "synthetic-ticker-02.txt"],
        "Wealthsimple: Originalinventar und getrennte synthetische Vergleichsfälle")
    var checks = 1
    var protectedRows = 0
    for fixture in original.cases {
        let preview = try parsePDFText(input(fixture.file), context: context)
        let failures = fixture.transactions.compactMap(\.failure)
        try require(
            fixture.errors.isEmpty && !failures.isEmpty && failures.allSatisfy { $0.contains("Ticker-Symbol fehlt") }
                && preview.source == "Wealthsimple Investments Inc." && preview.errors.count == 1
                && preview.errors[0].contains("Ticker-Symbol fehlt")
                && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Wealthsimple: Originalbeleg mit fehlendem Ticker bleibt vollständig ungebucht \(fixture.file): \(preview.errors)")
        protectedRows += failures.count
        checks += 1
    }
    var bookings = 0
    var tradePairs = 0
    for fixture in resolved.cases {
        let preview = try parsePDFText(input(fixture.file), context: context)
        let entries = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let securities = Dictionary(uniqueKeysWithValues: preview.securities.map { ($0.id, $0) })
        try require(
            fixture.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                && entries.count == fixture.transactions.count && (preview.skippedItems ?? []).isEmpty,
            "Wealthsimple: Originalvergleich mit ergänzten Tickern \(fixture.file): \(preview.errors)")
        checks += 1
        for (native, expected) in zip(entries, fixture.transactions) {
            let security = native.securityId.flatMap { securities[$0] }
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            let units = zip(native.units, expected.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency
                    && scaled($0.amount, by: 100) == scaled($1.amount)
                    && $0.forexCurrency == $1.forexCurrency && $0.forexAmount == nil && $0.exchangeRate == nil
            }
            try require(
                expected.failure == nil && native.type == expected.type && native.date == date
                    && scaled(native.amount, by: 100) == scaled(expected.amount)
                    && scaled(native.shares, by: 100_000_000) == scaled(expected.shares)
                    && native.currency == expected.currency && native.note == expected.note && native.exDate == expected.exDate
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency
                    && security?.isin == expected.isin && security?.wkn == expected.wkn
                    && units && native.units.count == expected.units.count,
                "Wealthsimple: Originalbuchung \(fixture.file) \(date) \(native.type)")
            checks += 1
            if let cross = native.crossEntryId {
                let counterpart = preview.transactions.filter { $0.crossEntryId == cross && $0.ownerType == "account" }
                try require(
                    counterpart.count == 1 && counterpart[0].ownerId == account.id && native.ownerId == depot.id
                        && counterpart[0].type == native.type && counterpart[0].amount == native.amount
                        && counterpart[0].date == native.date && counterpart[0].securityId == native.securityId
                        && counterpart[0].shares == "0" && counterpart[0].units.isEmpty,
                    "Wealthsimple: Atomare Depot-/Kontogegenbuchung")
                tradePairs += 1
                checks += 1
            }
        }
        bookings += entries.count
        let document = PortfolioDocument(
            baseCurrency: "CAD", securities: preview.securities, accounts: [account], portfolios: [depot],
            transactions: preview.transactions)
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        let byID = Dictionary(uniqueKeysWithValues: reread.transactions.map { ($0.id, $0) })
        let pairs = Dictionary(grouping: reread.transactions.filter { $0.crossEntryId != nil }, by: \.crossEntryId)
        try require(
            reread.securities.count == securities.count && reread.securities.allSatisfy { security in
                securities[security.id]?.ticker == security.ticker && securities[security.id]?.name == security.name
            } && byID.count == preview.transactions.count && pairs.values.allSatisfy { $0.count == 2 }
                && preview.transactions.allSatisfy { entry in
                    guard let next = byID[entry.id] else { return false }
                    return next.ownerId == entry.ownerId && next.securityId == entry.securityId
                        && next.type == entry.type && next.date == entry.date && scaled(next.amount) == scaled(entry.amount)
                        && scaled(next.shares) == scaled(entry.shares) && next.units == entry.units && next.note == entry.note
                }, "Wealthsimple: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(protectedRows == 4 && bookings == 93 && tradePairs == 43,
                "Wealthsimple: geprüfte Anzahl Buchungen, Schutzgrenzen und Paare")
    checks += 1
    let safe = try input("synthetic-ticker-02.txt")
    let blocked = try input("DepotStatement02.txt")
    for (find, replacement) in [
        ("100.00 CAD – – $100.00", "100.00 CAD – – $100.01"),
        ("CAD @ 1.3535", "CAD @ 1.4535"),
        ("Total - Management Fees 7 -$4.17", "Total - Management Fees 7 -$4.18"),
        ("Gross management fee to Wealthsimple – – -$4.46", "Unbekannte Gebühr – – -$4.46"),
    ] {
        try require(safe.contains(find), "Wealthsimple: Mutationsgrundlage")
        let rejected = parsePDFText(safe.replacingOccurrences(of: find, with: replacement), context: context)
        try require(
            rejected.errors.count == 1 && rejected.transactions.isEmpty && rejected.securities.isEmpty,
            "Wealthsimple: Widerspruch in Buchungsbeträgen blockiert den gesamten Report")
        checks += 2
    }
    var wrongCurrency = context
    wrongCurrency.accountCurrency = "USD"
    let rejected = parsePDFText(safe, context: wrongCurrency)
    try require(rejected.errors.count == 1 && rejected.transactions.isEmpty,
                "Wealthsimple: CAD-Zielkonto erforderlich")
    checks += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "safe", filename: "Vollständig.pdf", text: safe),
        PDFImportInput(id: "missing", filename: "Ohne Kennung.pdf", text: blocked),
    ], context: context)
    let all = assembleImportBatch(batch, including: ["safe", "missing"])
    let selected = assembleImportBatch(batch, including: ["safe"])
    try require(
        all.preview.errors.count == 1 && all.preview.errors[0].hasPrefix("Ohne Kennung.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 31
            && Set(selected.transactionFileIds.values) == ["safe"],
        "Wealthsimple: Ausgeschlossener Beleg beeinflusst den vollständigen Report nicht")
    return checks + 1
}

struct WealthsimpleCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.wealthsimple"
  static func run() async throws -> Int { try runWealthsimpleChecks() }
}
