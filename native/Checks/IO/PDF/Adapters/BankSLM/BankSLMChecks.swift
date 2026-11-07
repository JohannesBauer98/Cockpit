import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runBankSLMChecks() throws -> Int {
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
            struct Existing: Decodable {
                let isin: String?
                let currency: String?
            }
            let fixtures: [Fixture]
            let existingSecurity: Existing
        }
        let cases: [Sample]
        let provenance: Provenance
    }

    let folder = ReferenceCase.resolve("reference/bankslm", isDirectory: true)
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
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count && preview.source == "Bank SLM AG", "Aussteller \(preview.source)")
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
    try require(discrepancies.isEmpty, "Bank SLM AG\n" + discrepancies.joined(separator: "\n"))
    let variants = try JSONDecoder().decode(
        [Oracle].self, from: Data(contentsOf: folder.appendingPathComponent("variants.pp-0.90.0.json")))
    for variant in variants {
        let expectedRows = variant.cases.flatMap(\.transactions)
        let names = variant.provenance.fixtures.map(\.file)
        try require(expectedRows.count == names.count, "Bank-SLM-Variantenreferenz")
        var securities: [Security] = []
        if let isin = variant.provenance.existingSecurity.isin,
           let currency = variant.provenance.existingSecurity.currency {
            securities = [Security(id: "existing", name: "Existing reference security", currency: currency, isin: isin)]
        }
        for (index, pair) in zip(names, expectedRows).enumerated() {
            let (name, expected) = pair
            let target = ImportContext(
                accountId: "cash-\(expected.currency)", portfolioId: "depot",
                existingSecurities: securities, accountCurrency: expected.currency)
            let preview = try parsePDFText(fixture(name), context: target)
            let rows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(preview.errors.isEmpty && rows.count == 1
                        && (securities.isEmpty || preview.securities.isEmpty),
                        "Bank SLM legt keinen doppelten Titel an: \(name), \(preview.errors)")
            securities += preview.securities
            let security = securities.first { $0.id == rows[0].securityId }
            try require(securities.count == 1 && security?.isin == expected.isin
                        && security?.wkn == expected.wkn && security?.currency == expected.securityCurrency
                        && (index == 0 || preview.securities.isEmpty), "Bank SLM verwendet den vorhandenen Titel: \(name)")
            try compare(rows[0], expected)
            checks += 4
        }
    }

    let chf = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "CHF")
    let eur = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let trade = try fixture("Kauf01.txt")
    let sale = try fixture("Verkauf02.txt")
    let income = try fixture("Dividende02.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = chf) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
                    "Bank SLM sperrt \(label)")
        checks += 1
    }
    try reject(trade.replacingOccurrences(of: "1.241652", with: "1.251652"), "abweichenden Wechselkurs")
    try reject(sale.replacingOccurrences(of: "2'281 3.09", with: "2'282 3.09"), "abweichende Teilausführungsstückzahl")
    try reject(trade.replacingOccurrences(of: "-92'658.45", with: "-92'658.55"), "abweichenden Nettobetrag")
    try reject(trade.replacingOccurrences(of: "Netto CHF -", with: "Netto CHF "), "abweichendes Nettovorzeichen")
    try reject(income.replacingOccurrences(of: "EUR -884.00", with: "EUR 884.00"), "abweichendes Steuervorzeichen", context: eur)
    try reject(income.replacingOccurrences(of: "CHF 3'302.00", with: "CHF 3'303.00"), "abweichenden Devisengegenwert", context: eur)
    try reject(income.replacingOccurrences(of: "Bestand: 17'000", with: "Bestand: 17'001"), "abweichenden Dividendenbestand", context: eur)
    try reject(trade + "\n" + income, "zusammengesetzte Datei")
    try reject(trade, "falsches Zielkonto", context: eur)
    try reject(trade, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "CHF"))
    let existing = Security(id: "known", name: "Nokia Corp Inhaber-Aktien", currency: "EUR", wkn: "472672")
    let saved = ImportContext(accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "CHF")
    let result = parsePDFText(trade, context: saved)
    try require(result.errors.isEmpty && result.securities.isEmpty && result.transactions.count == 2
                && result.transactions.allSatisfy { $0.securityId == existing.id },
                "Bank SLM verwendet einen vorhandenen Valor ohne ISIN")
    let typographic = parsePDFText(trade.replacingOccurrences(of: "17'000", with: "17’000"), context: chf)
    try require(typographic.errors.isEmpty && typographic.transactions.count == 2 && typographic.transactions[0].shares == "17000",
                "Bank SLM verarbeitet typografische Tausendertrennzeichen")
    return checks + 2
}

struct BankSLMCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.bankslm"
  static func run() async throws -> Int { try runBankSLMChecks() }
}
