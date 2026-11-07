import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runLGTBankChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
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
                let isin: String?
                let wkn: String?
                let securityCurrency: String?
                let securityName: String?
                let note: String?
                let exDate: String?
                let units: [Unit]
                let failure: String?
            }
            let file: String
            let errors: [String]
            let transactions: [Row]
        }
        struct Provenance: Decodable {
            struct Fixture: Decodable {
                let file: String
            }
            let fixtures: [Fixture]
        }
        let cases: [Sample]
        let provenance: Provenance
    }

    let folder = ReferenceCase.resolve("reference/lgtbank", isDirectory: true)
    let oracle = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    func fixture(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func scaled(_ value: String?, _ factor: Decimal) -> Decimal? {
        value.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }.map { $0 * factor }
    }
    func timestamp(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }
    func compare(_ actual: Transaction, _ expected: Oracle.Sample.Row) throws {
        try require(actual.type == expected.type && actual.date == timestamp(expected.date)
                    && scaled(actual.amount, 100) == scaled(expected.amount, 1)
                    && actual.currency == expected.currency
                    && scaled(actual.shares, 100_000_000) == scaled(expected.shares, 1)
                    && actual.note == expected.note && actual.exDate == timestamp(expected.exDate),
                    "Finanzdaten \(actual.type), \(actual.amount), \(actual.shares), \(actual.date), \(actual.note ?? "-"), \(actual.exDate ?? "-")")
        let units = zip(actual.units, expected.units).allSatisfy { unit, original in
            unit.type == original.type && unit.currency == original.currency
                && scaled(unit.amount, 100) == scaled(original.amount, 1)
                && unit.forexCurrency == original.forexCurrency
                && scaled(unit.forexAmount, 100) == scaled(original.forexAmount, 1)
                && scaled(unit.exchangeRate, 1) == scaled(original.exchangeRate, 1)
        }
        try require(units && actual.units.count == expected.units.count,
                    "Einheiten \(actual.units)")
    }
    var checks = 0
    var discrepancies: [String] = []
    for sample in oracle.cases {
        do {
            let currency = sample.transactions.first?.currency ?? "EUR"
            let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: currency)
            let preview = try parsePDFText(fixture(sample.file), context: context)
            let sourceRows = sample.transactions.filter { $0.failure == nil }
            let actualRows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count && preview.source == "LGT Bank AG", "Aussteller \(preview.source)")
            try require(preview.errors.isEmpty && actualRows.count == sourceRows.count
                        && (preview.skippedItems ?? []).isEmpty,
                        "Buchungen \(actualRows.count), \(preview.errors)")
            checks += 1
            for (actual, expected) in zip(actualRows, sourceRows) {
                try compare(actual, expected)
                let security = preview.securities.first { $0.id == actual.securityId }
                try require(security?.isin == expected.isin && security?.wkn == expected.wkn && security?.currency == expected.securityCurrency
                            && security?.name == expected.securityName, "Wertpapier \(security?.name ?? "-")")
                if ["BUY", "SELL"].contains(expected.type) {
                    let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                    try require(actual.ownerType == "portfolio" && actual.ownerId == "depot" && actual.crossEntryId != nil
                                && cash.count == 1 && cash[0].ownerId == "cash" && cash[0].type == actual.type
                                && cash[0].date == actual.date && cash[0].amount == actual.amount
                                && cash[0].currency == actual.currency && cash[0].securityId == actual.securityId
                                && cash[0].units.isEmpty && cash[0].shares == "0",
                                "Gegenbuchung")
                } else {
                    try require(actual.ownerType == "account" && actual.ownerId == "cash", "Kontobuchung")
                }
                checks += 4
            }
            let document = PortfolioDocument(
                baseCurrency: currency, securities: preview.securities,
                accounts: [Account(id: "cash", name: "Konto", currency: currency)],
                portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
                transactions: preview.transactions)
            let restored = try parsePortfolioXML(exportPortfolioXML(document))
            let actual = restored.transactions.sorted { $0.id < $1.id }
            let expected = document.transactions.sorted { $0.id < $1.id }
            try require(actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.id == $1.id && $0.ownerType == $1.ownerType && $0.ownerId == $1.ownerId
                    && $0.type == $1.type && $0.amount == $1.amount && $0.currency == $1.currency
                    && $0.date == $1.date && $0.note == $1.note && $0.units == $1.units
                    && $0.securityId == $1.securityId && $0.shares == $1.shares && $0.exDate == $1.exDate
                    && ($0.crossEntryId == nil) == ($1.crossEntryId == nil)
            }, "XML-Rundlauf")
            checks += 1
        } catch {
            discrepancies.append("\(sample.file): \(error)")
        }
    }
    try require(discrepancies.isEmpty, "LGT Bank AG\n" + discrepancies.joined(separator: "\n"))
    let chf = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "CHF")
    let usd = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD")
    let variants = try JSONDecoder().decode(
        [Oracle].self, from: Data(contentsOf: folder.appendingPathComponent("variants.pp-0.90.0.json")))
    for variant in variants {
        let names = variant.provenance.fixtures.map(\.file)
        let files = try names.map { PDFImportInput(id: $0, filename: $0, text: try fixture($0)) }
        let batch = parsePDFBatch(files, context: chf)
        let selected = assembleImportBatch(batch, including: Set(names))
        let rows = selected.preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let expectedRows = variant.cases.flatMap(\.transactions)
        try require(batch.securities.count == 1 && selected.preview.securities.count == 1
                    && selected.preview.errors.isEmpty && rows.count == expectedRows.count,
                    "LGT verwendet eine Wertpapierkennung in beiden Belegreihenfolgen: \(names)")
        let security = selected.preview.securities[0]
        for (row, expected) in zip(rows, expectedRows) {
            try require(row.securityId == security.id && security.isin == expected.isin
                        && security.name == expected.securityName && security.wkn == expected.wkn,
                        "LGT verwendet den zuerst importierten Titel weiter: \(names)")
            try compare(row, expected)
            checks += 3
        }
        checks += 1
    }
    let trade = try fixture("Kauf03.txt")
    let sale = try fixture("Verkauf02.txt")
    let dividend = try fixture("Dividende05.txt")
    let subscription = try fixture("Kauf04.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = chf) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
                    "LGT sperrt \(label)")
        checks += 1
    }
    try reject(trade.replacingOccurrences(of: "48'502.01", with: "48'502.21"), "abweichende Kontobelastung")
    try reject(trade.replacingOccurrences(of: "Anzahl 260", with: "Anzahl 261"), "abweichende Stückzahl")
    try reject(trade.replacingOccurrences(of: "Wertpapierkennnummer A0MW4N", with: "Wertpapierkennnummer A0"), "unvollständige Kennnummer")
    try reject(sale.replacingOccurrences(of: "CHF -8.80", with: "CHF 8.80"), "abweichendes Gebührenvorzeichen")
    try reject(subscription.replacingOccurrences(of: "2026457.055 USD", with: "2026457.055 CHF"), "unbelegte Fremdwährungsbuchung", context: usd)
    try reject(dividend.replacingOccurrences(of: "35 % CHF -68.60", with: "30 % CHF -68.60"), "abweichenden Steuersatz")
    try reject(dividend.replacingOccurrences(of: "Zu Ihren Gunsten CHF 127.40", with: "Zu Ihren Gunsten CHF 127.41"), "abweichende Gutschrift")
    try reject(dividend.replacingOccurrences(of: "Ex-Datum 30. März", with: "Ex-Datum 30. April"), "Ex-Tag nach der Valuta")
    try reject(trade + "\n" + dividend, "zusammengesetzte Datei")
    try reject(trade, "falsches Zielkonto", context: usd)
    try reject(trade, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "CHF"))
    let normalized = parsePDFText(trade.replacingOccurrences(of: "48'502.01", with: "48’502.01"), context: chf)
    try require(normalized.errors.isEmpty && normalized.transactions.count == 2
                && normalized.transactions[0].amount == "48502.01", "LGT verarbeitet typografische Tausendertrennzeichen")
    let parsedSale = parsePDFText(sale, context: chf)
    try require(parsedSale.errors.isEmpty && parsedSale.transactions.count == 2
                && parsedSale.transactions[0].note == "Auftragsnummer: 123295456 | Valorennummer 3176893",
                "LGT bezieht die Auftragsnummer aus der Abrechnung vor der Anlage")
    return checks + 2
}

struct LGTBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.lgtbank"
  static func run() async throws -> Int { try runLGTBankChecks() }
}
