import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runApoBankChecks() throws -> Int {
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
            struct Existing: Decodable {
                let isin: String?
                let currency: String?
            }
            let existingSecurity: Existing
        }
        let cases: [Sample]
        let provenance: Provenance
    }

    let folder = ReferenceCase.resolve("reference/apobank", isDirectory: true)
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
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count && preview.source == "apoBank - Deutsche Apotheker- und Ärztebank eG", "Aussteller \(preview.source)")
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
    try require(discrepancies.isEmpty, "apoBank - Deutsche Apotheker- und Ärztebank eG\n" + discrepancies.joined(separator: "\n"))
    let eur = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let buy = try fixture("Kauf01.txt")
    let sale = try fixture("Verkauf01.txt")
    let dividend = try fixture("Dividende01.txt")
    let variant = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: folder.appendingPathComponent("existing-security.pp-0.90.0.json")))
    guard let reference = variant.cases.first?.transactions.first,
          let isin = variant.provenance.existingSecurity.isin,
          let currency = variant.provenance.existingSecurity.currency else {
        throw CheckFailure(description: "apoBank Bestandsreferenz ist unvollständig")
    }
    let existing = Security(id: "known", name: "Existing reference security", currency: currency, isin: isin)
    let preview = parsePDFText(sale, context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "EUR"))
    try require(preview.errors.isEmpty && preview.transactions.count == 2 && preview.securities.isEmpty
                && preview.transactions.allSatisfy { $0.securityId == existing.id },
                "apoBank verwendet EUR-Bestandstitel ohne Dublette")
    try compare(preview.transactions[0], reference)
    checks += 3

    func reject(_ raw: String, _ label: String, context: ImportContext = eur) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
                    "apoBank sperrt \(label)")
        checks += 1
    }
    try reject(buy.replacingOccurrences(of: "Ausführungspreis: EUR 4,48", with: "Ausführungspreis: EUR 4,47"), "abweichenden Stückpreis")
    try reject(buy.replacingOccurrences(of: "Am 06.10.2022", with: "Am 05.10.2022"), "abweichenden Ausführungstag")
    try reject(buy.replacingOccurrences(of: "Konto 76161273 EUR -847,44", with: "Konto 76161273 EUR -847,45"), "abweichende Belastung")
    try reject(sale.replacingOccurrences(of: "Devisenkurs: EUR/USD 1,18205", with: "Devisenkurs: USD/EUR 1,18205"), "abweichendes Devisenpaar")
    try reject(sale.replacingOccurrences(of: "1,18205", with: "1,20205"), "abweichenden Devisenkurs")
    try reject(dividend.replacingOccurrences(of: "Kapitalertragsteuer EUR -0,02", with: "Kapitalertragsteuer EUR 0,02"), "abweichendes Steuervorzeichen")
    try reject(dividend.replacingOccurrences(of: "mit Valuta 27.08.2025", with: "mit Valuta 28.08.2025"), "abweichende Dividendenvaluta")
    try reject(dividend.replacingOccurrences(of: "Nominal/Stück 0,707", with: "Nominal/Stück 0,907"), "abweichende Dividendenstückzahl")
    try reject(buy + "\n" + dividend, "zusammengesetzten Beleg")
    try reject(sale, "falsches Zielkonto", context: ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"))
    try reject(buy, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "EUR"))

    let rounded = sale.replacingOccurrences(of: "Ausführungspreis: USD 28,17", with: "Ausführungspreis: USD 28,20")
        .replacingOccurrences(of: ": USD 6,65", with: ": USD 6,66")
    let roundingPreview = parsePDFText(rounded, context: eur)
    let unit = roundingPreview.transactions.first?.units.first
    try require(roundingPreview.errors.isEmpty && roundingPreview.transactions.count == 2
                && roundingPreview.transactions.allSatisfy { $0.amount == "5.63" }
                && unit?.forexAmount == "6.65" && unit?.exchangeRate == "0.8459879024",
                "apoBank übernimmt die Originalumrechnung bei einer belegten Cent-Rundung")
    return checks + 1
}

struct ApoBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.apobank"
  static func run() async throws -> Int { try runApoBankChecks() }
}
