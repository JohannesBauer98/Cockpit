import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runEasyBankChecks() throws -> Int {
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

    let folder = ReferenceCase.resolve("reference/easybankag", isDirectory: true)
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
            let sourceRows = sample.transactions.filter { $0.failure == nil }
            let sourceSkips = sample.transactions.filter { $0.failure != nil }
            let actualRows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && preview.source == "easybank AG", "Aussteller \(preview.source)")
            if !sourceSkips.isEmpty {
                try require(sourceRows.isEmpty && preview.errors.count == 1
                            && preview.errors[0].contains(sample.file.contains("Storno") ? "Dividendenstorno" : "Kapitalmaßnahme")
                            && preview.transactions.isEmpty && preview.securities.isEmpty,
                            "Geschützte Buchung \(preview.errors)")
                checks += 2
                continue
            }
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
                try require(security?.isin == expected.isin && security?.currency == expected.securityCurrency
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
    try require(discrepancies.isEmpty, "easybank AG\n" + discrepancies.joined(separator: "\n"))
    let euro = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let usd = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD")
    let trade = try fixture("Kauf01.txt")
    let fx = try fixture("Kauf35.txt")
    let income = try fixture("Dividende25.txt")
    let statement = try fixture("Depotauszug01.txt")
    let tax = try fixture("Steuerkorrektur03.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = euro) throws {
        let preview = parsePDFText(raw, context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty
                    && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty,
                    "easybank schützt \(label)")
        checks += 1
    }
    try reject(trade.replacingOccurrences(of: "-468,43 EUR", with: "468,43 EUR"), "widersprüchliche Abrechnungsrichtung")
    try reject(trade.replacingOccurrences(of: "-3,-- EUR", with: "-4,-- EUR"), "widersprüchliche Handelskosten")
    try reject(trade + "\n" + income, "zusammengesetzten Beleg")
    try reject(trade, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "EUR"))
    try reject(fx, "falsche Kontowährung")
    try reject(fx.replacingOccurrences(of: "-551,42 EUR", with: "-551,00 EUR"), "widersprüchlichen Devisenzwischenbetrag", context: usd)
    try reject(income.replacingOccurrences(of: "1,1544", with: "1,1644"), "widersprüchlichen Devisenkurs")
    try reject(income.replacingOccurrences(of: "Devisenprovision: -0,32 EUR", with: "Devisenprovision: -0,32"), "unlesbare Fremdwährungskosten")
    try reject(statement.replacingOccurrences(of: "28.06 2.000,00", with: "28.06 Betrag fehlt"), "unvollständige Buchungszeile")
    try reject(tax.replacingOccurrences(of: "7,48 EUR", with: "7,48 USD"), "falsche Steuergutschriftwährung")
    let mismatch = parsePDFText(statement.replacingOccurrences(of: "6.974,89", with: "6.974,99"), context: euro)
    try require(mismatch.errors.isEmpty && mismatch.transactions.count == 1
                && mismatch.warnings.contains { $0.contains("Salden nicht überein") },
                "easybank zeigt Saldenabweichung")
    let fxPreview = parsePDFText(fx, context: usd)
    try require(fxPreview.errors.isEmpty && fxPreview.transactions.count == 2
                && fxPreview.warnings.contains { $0.contains("Devisenumrechnung") },
                "easybank zeigt Abweichung der nach PP konvertierten Kosten")
    let bank = parsePDFText("BAWAG AG Niederlassung Deutschland | Musterstraße", context: euro)
    try require(bank.source == "BAWAG AG", "BAWAG Deutschland bleibt eigenständig")
    let existing = Security(id: "known", name: "Vorhanden", currency: "EUR", isin: "DE000A0F5UK5")
    let reuse = parsePDFText(trade, context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "EUR"))
    try require(reuse.errors.isEmpty && reuse.securities.isEmpty && reuse.transactions.count == 2
                && reuse.transactions.allSatisfy { $0.securityId == existing.id },
                "easybank verwendet vorhandenes Wertpapier")
    return checks + 4
}

struct EasyBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.easybank"
  static func run() async throws -> Int { try runEasyBankChecks() }
}
