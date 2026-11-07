import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runWeberbankChecks() throws -> Int {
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

    let folder = ReferenceCase.resolve("reference/weberbank", isDirectory: true)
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
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count && preview.source == "Weberbank Actiengesellschaft", "Aussteller \(preview.source)")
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
    try require(discrepancies.isEmpty, "Weberbank Actiengesellschaft\n" + discrepancies.joined(separator: "\n"))
    let eur = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let variants = try JSONDecoder().decode(
        [Oracle].self, from: Data(contentsOf: folder.appendingPathComponent("existing-security.pp-0.90.0.json")))
    for variant in variants {
        guard let isin = variant.provenance.existingSecurity.isin,
              let currency = variant.provenance.existingSecurity.currency else {
            throw CheckFailure(description: "Weberbank Originalreferenz mit Bestandswertpapier ist unvollständig")
        }
        let existing = Security(id: "known", name: "Existing reference security", currency: currency, isin: isin)
        let context = ImportContext(
            accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "EUR")
        for sample in variant.cases {
            let preview = try parsePDFText(fixture(sample.file), context: context)
            let rows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && preview.errors.isEmpty && rows.count == sample.transactions.count
                        && preview.securities.isEmpty && rows.allSatisfy { $0.securityId == existing.id },
                        "Weberbank verwendet das bestehende EUR-Wertpapier: \(sample.file)")
            for (actual, expected) in zip(rows, sample.transactions) {
                try compare(actual, expected)
                checks += 2
            }
            checks += 1
        }
    }

    let bond = try fixture("Kauf02.txt")
    let sale = try fixture("Verkauf02.txt")
    let dividend = try fixture("Dividende02.txt")
    let fx = try fixture("Dividende03.txt")
    let coupon = try fixture("Dividende04.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = eur) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
                    "Weberbank sperrt \(label)")
        checks += 1
    }
    try reject(bond.replacingOccurrences(of: "11,207 vom", with: "11,307 vom"), "abweichenden Handelsdevisenkurs")
    try reject(bond.replacingOccurrences(of: "07.04.2026 1.111,28- EUR", with: "07.04.2026 1.112,28- EUR"),
               "abweichenden Stückzins")
    try reject(sale.replacingOccurrences(of: "558,03 EUR", with: "558,13 EUR"), "abweichenden Steuerausgleich")
    try reject(sale.components(separatedBy: "Steuerliche Ausgleichrechnung")[0] + "Steuerliche Ausgleichrechnung",
               "abgeschnittenen Steuerausgleich")
    try reject(dividend.replacingOccurrences(of: "15,60- EUR", with: "15,60 EUR"), "abweichendes Quellensteuervorzeichen")
    try reject(dividend.replacingOccurrences(of: "Ex-Tag 09.02.2026", with: "Ex-Tag 19.02.2026"), "Ex-Tag nach Auszahlung")
    try reject(fx.replacingOccurrences(of: "7,4820", with: "7,4920"), "abweichenden Ertragsdevisenkurs")
    try reject(coupon.replacingOccurrences(of: "Zinssatz p. a. 1,375", with: "Zinssatz p. a. 1,385"), "abweichenden Kupon")
    try reject(bond + "\n" + dividend, "zusammengesetzte Datei")
    try reject(bond, "falsches Zielkonto", context: ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"))
    try reject(bond, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "EUR"))

    let creditable = dividend.replacingOccurrences(of: "Einbehaltene Quellensteuer 15 % auf 104,00 EUR 15,60- EUR\n", with: "")
    let onlyCredit = parsePDFText(creditable, context: eur)
    try require(onlyCredit.errors.isEmpty && onlyCredit.transactions.count == 1
                && onlyCredit.transactions[0].amount == "77.43"
                && onlyCredit.transactions[0].units.map(\.amount) == ["10.4", "0.57", "15.6"],
                "Weberbank übernimmt anrechenbare Quellensteuer bei fehlender einbehaltener Quellensteuer")
    let debit = sale.replacingOccurrences(of: "Valuta 18.06.2026 zu Gunsten", with: "Valuta 18.06.2026 zu Lasten")
    let onlySale = parsePDFText(debit, context: eur)
    try require(onlySale.errors.isEmpty && onlySale.transactions.count == 2
                && onlySale.transactions.allSatisfy { $0.type == "SELL" && $0.amount == "22719.9" }
                && onlySale.warnings.contains(where: { $0.contains("Belastung") }),
                "Weberbank bucht eine Ausgleichsbelastung nicht als Erstattung")
    return checks + 2
}

struct WeberbankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.weberbank"
  static func run() async throws -> Int { try runWeberbankChecks() }
}
