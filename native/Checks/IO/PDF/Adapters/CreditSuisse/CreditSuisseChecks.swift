import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runCreditSuisseChecks() throws -> Int {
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
        let cases: [Sample]
    }

    let folder = ReferenceCase.resolve("reference/creditsuisseag", isDirectory: true)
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
    var checks = 0
    var discrepancies: [String] = []
    for sample in oracle.cases {
        do {
            let currency = sample.transactions.first?.currency ?? "EUR"
            let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: currency)
            let preview = try parsePDFText(fixture(sample.file), context: context)
            if sample.file == "Verkauf02.txt" {
                try require(sample.errors.isEmpty && sample.transactions.count == 2
                            && sample.transactions[0].amount == "11171852"
                            && sample.transactions[1].type == "FEES_REFUND" && sample.transactions[1].amount == "4469"
                            && preview.source == "Credit Suisse AG" && preview.errors.count == 1
                            && preview.errors[0].contains("111673.83 USD") && preview.errors[0].contains("111763.21 USD")
                            && preview.transactions.isEmpty && preview.securities.isEmpty,
                            "Widersprüchliche Verkaufsgutschrift wird atomar gesperrt: \(preview.errors)")
                checks += 2
                continue
            }
            let sourceRows = sample.transactions.filter { $0.failure == nil }
            let actualRows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && preview.source == "Credit Suisse AG", "Aussteller \(preview.source)")
            try require(preview.errors.isEmpty && actualRows.count == sourceRows.count
                        && (preview.skippedItems ?? []).isEmpty,
                        "Buchungen \(actualRows.count), \(preview.errors)")
            checks += 1
            for (actual, expected) in zip(actualRows, sourceRows) {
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
    try require(discrepancies.isEmpty, "Credit Suisse AG\n" + discrepancies.joined(separator: "\n"))
    let usd = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD")
    let buy = try fixture("Kauf01.txt")
    let bond = try fixture("Kauf02.txt")
    let income = try fixture("Dividende02.txt")
    let sale = try fixture("Verkauf02.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = usd) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
                    "Credit Suisse sperrt \(label)")
        checks += 1
    }
    try reject(buy.replacingOccurrences(of: "Belastung USD 27,734.70", with: "Belastung USD 27,734.72"), "abweichende Belastung")
    try reject(buy.replacingOccurrences(of: "103 14800075391312", with: "104 14800075391312"), "abweichende Teilausführungsstückzahl")
    try reject(buy.replacingOccurrences(of: "Internet-Vergünstigung USD - 41.81", with: "Internet-Vergünstigung EUR - 41.81"), "abweichende Währung der Vergünstigung")
    try reject(bond.replacingOccurrences(of: "Zins 158 Tage USD 5,486.11", with: "Zins 158 Tage USD 5,486.21"), "abweichenden Stückzins")
    try reject(income.replacingOccurrences(of: "Quellensteuer USD - 167.00", with: "Quellensteuer USD 167.00"), "abweichendes Steuervorzeichen")
    try reject(income.replacingOccurrences(of: "14.12.2020", with: "07.01.2021"), "Ex-Tag nach der Valuta")
    try reject(buy + "\n" + sale, "zusammengesetzten Handelsbeleg")
    try reject(buy, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "USD"))
    try reject(buy, "abweichendes Konto", context: ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR"))
    let existing = Security(id: "existing", name: "Bestand", currency: "USD", isin: "US46284V1017", wkn: "26754105")
    let reuse = parsePDFText(buy, context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "USD"))
    try require(reuse.errors.isEmpty && reuse.securities.isEmpty && reuse.transactions.count == 3
                && reuse.transactions.allSatisfy { $0.securityId == existing.id }
                && reuse.warnings.contains(where: { $0.contains("Auslandskosten") }),
                "Credit Suisse übernimmt den bestehenden Valor und meldet nicht separat ausgewiesene Auslandskosten")
    let batch = parsePDFBatch(
        [PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
         PDFImportInput(id: "sale", filename: "Verkauf.pdf", text: sale)], context: usd)
    let all = assembleImportBatch(batch, including: ["buy", "sale"])
    let clean = assembleImportBatch(batch, including: ["buy"])
    try require(!all.preview.errors.isEmpty && clean.preview.errors.isEmpty
                && clean.preview.transactions.count == 3 && clean.preview.securities.count == 1,
                "Credit Suisse lässt die gültige Datei bei ausgeschlossenem Schutzfall auswählen")
    let plainCosts = buy.replacingOccurrences(of: "Kosten und Abgaben Ausland", with: "Kosten und Abgaben")
    let plain = parsePDFText(plainCosts, context: usd)
    let fees = plain.transactions.first(where: { $0.ownerType == "portfolio" })?.units
    try require(plain.errors.isEmpty && plain.transactions.count == 3 && plain.warnings.isEmpty
                && fees?.last == TransactionUnit(type: "FEE", amount: "2", currency: "USD"),
                "Credit Suisse erhält separat ausgewiesene Kosten und Abgaben")
    return checks + 3
}

struct CreditSuisseCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.creditsuisse"
  static func run() async throws -> Int { try runCreditSuisseChecks() }
}
