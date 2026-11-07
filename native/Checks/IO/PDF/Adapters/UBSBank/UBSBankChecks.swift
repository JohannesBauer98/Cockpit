import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runUBSBankChecks() throws -> Int {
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

    let folder = ReferenceCase.resolve("reference/ubsag", isDirectory: true)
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
    let tickers = ["Dividende01.txt": "NKE", "Dividende02.txt": "SHEL", "Verkauf02.txt": "ROG",
                   "Verkauf03.txt": "VZ", "Verkauf04.txt": "LISP", "Verkauf06.txt": "VTRSV"]
    var checks = 0
    var discrepancies: [String] = []
    for sample in oracle.cases {
        do {
            let currency = sample.transactions.first?.currency ?? "EUR"
            let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: currency)
            let preview = try parsePDFText(fixture(sample.file), context: context)
            let sourceRows = sample.transactions.filter { $0.failure == nil }
            let actualRows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count && preview.source == "UBS Switzerland AG", "Aussteller \(preview.source)")
            try require(preview.errors.isEmpty && actualRows.count == sourceRows.count
                        && (preview.skippedItems ?? []).isEmpty,
                        "Buchungen \(actualRows.count), \(preview.errors)")
            checks += 1
            for (actual, expected) in zip(actualRows, sourceRows) {
                try compare(actual, expected)
                let security = preview.securities.first { $0.id == actual.securityId }
                try require(security?.isin == expected.isin && security?.wkn == expected.wkn && security?.currency == expected.securityCurrency
                            && security?.name == expected.securityName && security?.ticker == tickers[sample.file],
                            "Wertpapier \(security?.name ?? "-")")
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
            try require(restored.securities.count == document.securities.count && zip(restored.securities, document.securities).allSatisfy {
                $0.id == $1.id && $0.name == $1.name && $0.isin == $1.isin && $0.wkn == $1.wkn && $0.ticker == $1.ticker
            }, "Valor und Börsenkürzel im XML")
            checks += 2
        } catch {
            discrepancies.append("\(sample.file): \(error)")
        }
    }
    try require(discrepancies.isEmpty, "UBS Switzerland AG\n" + discrepancies.joined(separator: "\n"))
    let variants = try JSONDecoder().decode(
        [Oracle].self, from: Data(contentsOf: folder.appendingPathComponent("existing-security.pp-0.90.0.json")))
    for variant in variants {
        for sample in variant.cases {
            guard let row = sample.transactions.first,
                  let isin = variant.provenance.existingSecurity.isin,
                  let currency = variant.provenance.existingSecurity.currency else {
                throw CheckFailure(description: "UBS Originalreferenz mit Bestandswertpapier ist unvollständig")
            }
            let existing = Security(id: "known", name: "Existing reference security", currency: currency, isin: isin)
            let context = ImportContext(
                accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: row.currency)
            let result = try parsePDFText(fixture(sample.file), context: context)
            let rows = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && row.failure == nil && result.errors.isEmpty && rows.count == 1
                        && result.securities.isEmpty && rows[0].securityId == existing.id
                        && existing.currency == row.securityCurrency, "UBS übernimmt Bestandswertpapier \(sample.file)")
            try compare(rows[0], row)
            checks += 3
        }
    }

    let chf = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "CHF")
    let usd = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD")
    let electronic = try fixture("Kauf01.txt")
    let trade = try fixture("Kauf03.txt")
    let sale = try fixture("Verkauf03.txt")
    let dividend = try fixture("Dividende01.txt")
    let fee = try fixture("Depotgebuehren01.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = chf) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
                    "UBS sperrt \(label)")
        checks += 1
    }
    try reject(trade.replacingOccurrences(of: "100 N-Akt Cisco", with: "101 N-Akt Cisco"), "widersprüchliche Stückzahl")
    try reject(trade.replacingOccurrences(of: "0.9987", with: "0.9887"), "widersprüchlichen Wechselkurs")
    try reject(sale.replacingOccurrences(of: "USD 2 156.69", with: "USD 2 156.68"), "abweichenden Fremdwährungszwischenbetrag")
    try reject(dividend.replacingOccurrences(of: "USD -1.83", with: "USD 1.83"), "ungültiges Steuervorzeichen")
    try reject(fee.replacingOccurrences(of: "7.70 % 7.28", with: "7.70 % 7.29"), "abweichende Mehrwertsteuer")
    try reject(trade + "\n" + dividend, "zusammengesetzte Datei")
    try reject(electronic, "abweichende Kontowährung")
    try reject(trade, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "CHF"))
    let wrong = Security(id: "wrong", name: "Bestand", currency: "EUR", isin: "LU0950674175")
    let unsupported = ImportContext(accountId: "cash", portfolioId: "depot", existingSecurities: [wrong], accountCurrency: "USD")
    try reject(electronic, "Bestandswährung ohne Belegkurs", context: unsupported)
    let wrongValor = Security(id: "wrong", name: "Bestand", currency: "CHF", isin: "US17275R1023", wkn: "12345")
    try reject(trade, "abweichenden Valor im Bestand", context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [wrongValor], accountCurrency: "CHF"))
    let alternate = electronic.replacingOccurrences(of: "4'890.60", with: "4’890.60")
    let normalized = parsePDFText(alternate, context: usd)
    try require(normalized.errors.isEmpty && normalized.transactions.count == 2 && normalized.transactions[0].amount == "4919.95",
                "UBS verarbeitet typografische Schweizer Tausendertrennzeichen")
    let rateNotice = parsePDFText(trade, context: chf)
    let capital = try parsePDFText(fixture("Verkauf04.txt"), context: chf)
    let year = try parsePDFText(fixture("Verkauf06.txt"), context: chf)
    try require(rateNotice.warnings.contains(where: { $0.contains("Kehrwert") })
                && capital.warnings.contains(where: { $0.contains("Kapitalrückzahlung") })
                && year.warnings.contains(where: { $0.contains("anderen Jahr") }),
                "UBS zeigt Besonderheiten von Originalwerten und Belegdaten")
    let active = Security(id: "active", name: "Aktiv", currency: "USD", isin: "LU0950674175")
    let retired = Security(id: "old", name: "Inaktiv", currency: "CHF", isin: "LU0950674175", retired: true)
    let duplicate = parsePDFText(electronic, context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [retired, active], accountCurrency: "USD"))
    try require(duplicate.errors.isEmpty && duplicate.securities.isEmpty && duplicate.transactions.count == 2
                && duplicate.transactions.allSatisfy { $0.securityId == active.id }
                && !duplicate.transactions.flatMap(\.units).contains(where: { $0.type == "GROSS_VALUE" }),
                "UBS verwendet den aktiven Titel bei stillgelegter Dublette")
    return checks + 3
}

struct UBSBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.ubsbank"
  static func run() async throws -> Int { try runUBSBankChecks() }
}
