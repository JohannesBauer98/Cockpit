import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runGladbacherBankChecks() throws -> Int {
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

    let folder = ReferenceCase.resolve("reference/gladbacherbankag", isDirectory: true)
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
            if sample.file == "Verkauf02.txt" {
                try require(sample.errors.isEmpty && sample.transactions.count == 1
                            && sample.transactions[0].amount == "209261"
                            && sample.transactions[0].units.contains(where: { $0.type == "TAX" && $0.amount == "3523" })
                            && preview.source == "Gladbacher Bank AG" && preview.errors.count == 1
                            && preview.errors[0].contains("2184.6 EUR") && preview.errors[0].contains("2219.83 EUR")
                            && preview.transactions.isEmpty && preview.securities.isEmpty,
                            "Gladbacher Bank sperrt die unzutreffende Bruttoermittlung: \(preview.errors)")
                checks += 2
                continue
            }
            let sourceRows = sample.transactions.filter { $0.failure == nil }
            let actualRows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count && preview.source == "Gladbacher Bank AG", "Aussteller \(preview.source)")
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
    try require(discrepancies.isEmpty, "Gladbacher Bank AG\n" + discrepancies.joined(separator: "\n"))
    let eur = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let buy = try fixture("Kauf01.txt")
    let sale = try fixture("Verkauf01.txt")
    let conflicting = try fixture("Verkauf02.txt")
    let dividend = try fixture("Dividende01.txt")
    let variant = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: folder.appendingPathComponent("existing-security.pp-0.90.0.json")))
    guard let reference = variant.cases.first?.transactions.first,
          let isin = variant.provenance.existingSecurity.isin,
          let currency = variant.provenance.existingSecurity.currency else {
        throw CheckFailure(description: "Gladbacher Bestandsreferenz ist unvollständig")
    }
    let existing = Security(id: "known", name: "Existing reference security", currency: currency, isin: isin)
    let preview = parsePDFText(dividend, context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "EUR"))
    try require(preview.errors.isEmpty && preview.transactions.count == 1 && preview.securities.isEmpty
                && preview.transactions[0].securityId == existing.id,
                "Gladbacher Bank verwendet EUR-Bestandstitel ohne Dublette")
    try compare(preview.transactions[0], reference)
    checks += 3

    func reject(_ raw: String, _ label: String, context: ImportContext = eur) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
                    "Gladbacher Bank sperrt \(label)")
        checks += 1
    }
    try reject(buy.replacingOccurrences(of: "Provision 15,00-", with: "Provision 15,10-"), "abweichende Provision")
    try reject(buy.replacingOccurrences(of: "Stück 28", with: "Stück 29"), "abweichende Stückzahl")
    try reject(buy.replacingOccurrences(of: "Valuta 20.12.2023", with: "Valuta 17.12.2023"), "Valuta vor dem Handel")
    try reject(sale.replacingOccurrences(of: "3.698,50 EUR", with: "3.698,60 EUR"), "abweichenden Nettoerlös")
    try reject(sale.replacingOccurrences(of: "zu Gunsten des Kontos", with: "zu Lasten des Kontos"), "abweichende Buchungsrichtung")
    try reject(dividend.replacingOccurrences(of: "1,1109", with: "1,1209"), "abweichenden Devisenkurs")
    try reject(dividend.replacingOccurrences(of: "1,76- EUR", with: "1,76 EUR"), "abweichendes Quellensteuervorzeichen")
    try reject(dividend.replacingOccurrences(of: "Wertstellung 28.12.2023", with: "Wertstellung 21.12.2023"), "Wertstellung vor Zahlbarkeit")
    try reject(buy + "\n" + dividend, "zusammengesetzten Beleg")
    try reject(sale, "falsches Zielkonto", context: ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"))
    try reject(buy, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "EUR"))

    let corrected = conflicting.replacingOccurrences(of: "Anrechenbare Quellensteuer 35,23- EUR\n", with: "")
    let correctedPreview = parsePDFText(corrected, context: eur)
    try require(correctedPreview.errors.isEmpty && correctedPreview.transactions.count == 2
                && correctedPreview.transactions.allSatisfy { $0.amount == "2092.61" },
                "Gladbacher Bank verarbeitet widerspruchsfreien abgeleiteten Verkauf")
    try require(correctedPreview.transactions[0].units.map(\.amount) == ["72.89", "4", "15", "0.1"],
                "Gladbacher Bank erhält nur die tatsächlichen Abzüge im abgeleiteten Verkauf")
    let credit = dividend.replacingOccurrences(of: "Einbehaltene Quellensteuer 15 % auf 13,00 USD 1,76- EUR\n", with: "")
    let creditPreview = parsePDFText(credit, context: eur)
    try require(creditPreview.errors.isEmpty && creditPreview.transactions.count == 1
                && creditPreview.transactions[0].amount == "8.71", "Gladbacher Bank übernimmt Quellensteuerersatz")
    try require(creditPreview.transactions[0].units.map(\.amount) == ["11.7", "1.17", "0.06", "1.76"],
                "Gladbacher Bank führt die ersatzweise anrechenbare Quellensteuer einmal")
    return checks + 4
}

struct GladbacherBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.gladbacherbank"
  static func run() async throws -> Int { try runGladbacherBankChecks() }
}
