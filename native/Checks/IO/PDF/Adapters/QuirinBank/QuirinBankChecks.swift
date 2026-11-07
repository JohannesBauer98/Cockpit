import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runQuirinBankChecks() throws -> Int {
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

    let folder = ReferenceCase.resolve("reference/quirinbankag", isDirectory: true)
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
            let actualRows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && preview.source == "Quirin Privatbank AG", "Aussteller \(preview.source)")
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
    try require(discrepancies.isEmpty, "Quirin Privatbank AG\n" + discrepancies.joined(separator: "\n"))
    let euro = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let legacy = try fixture("Kauf01.txt")
    let trade = try fixture("Kauf02.txt")
    let fx = try fixture("Kauf03.txt")
    let income = try fixture("Dividende04.txt")
    let tax = try fixture("Vorabpauschale01.txt")
    let cash = try fixture("Depotauszug01.txt")
    let quarter = try fixture("Quartalsbericht01.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = euro) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty
                    && (result.skippedItems ?? []).isEmpty, "Quirin schützt \(label)")
        checks += 1
    }
    try reject(trade.replacingOccurrences(of: "-3.997,09 EUR", with: "-3.997,35 EUR"), "abweichende Kaufabrechnung")
    try reject(fx.replacingOccurrences(of: "1,267300", with: "1,277300"), "abweichenden Wechselkurs")
    try reject(income.replacingOccurrences(of: "mit Valuta 26.07.2023", with: "mit Valuta 27.07.2023"), "widersprüchliche Ertragsvaluta")
    try reject(tax.replacingOccurrences(of: "Betrag EUR -4,66", with: "Betrag EUR -4,68"), "abweichenden Steuerbetrag")
    try reject(cash.replacingOccurrences(of: "Ref.: 86991330", with: "Ref. fehlt"), "fehlende Kontoauszugsreferenz")
    try reject(cash + "\n" + legacy, "gemischten Konto- und Wertpapierbeleg")
    try reject(quarter.replacingOccurrences(of: "Anzahl Transaktionen 19", with: "Anzahl Transaktionen 20"), "unvollständigen Quartalsbericht")
    try reject(quarter.replacingOccurrences(of: "51,82 Gegenwert", with: "51,83 Gegenwert"), "abweichende Quartalssumme")
    try reject(legacy, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "EUR"))
    try reject(cash, "falsche Kontowährung", context: ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"))
    let fee = quarter.replacingOccurrences(
        of: "36,1050 EUR -6,46 EUR 0,00 EUR -6,46 EUR",
        with: "36,1050 EUR -6,46 EUR -0,01 EUR -6,47 EUR")
        .replacingOccurrences(of: "51,82 Gegenwert", with: "51,83 Gegenwert")
    let feePreview = parsePDFText(fee, context: euro)
    let skips = feePreview.skippedItems ?? []
    try require(feePreview.errors.isEmpty && feePreview.transactions.count == 36 && skips.count == 1
                && skips[0].amount == "6.47" && skips[0].shares == "0.1789" && skips[0].isin == "LU1931974692"
                && skips[0].date == "2024-11-14T00:00:00" && !feePreview.warnings.isEmpty
                && !feePreview.securities.contains(where: { $0.isin == "LU1931974692" }),
                "Quirin überspringt Quartalsumsatz mit zusammengefassten Kosten")
    let mismatch = parsePDFText(cash.replacingOccurrences(of: "neuer Saldo 19,61", with: "neuer Saldo 19,62"), context: euro)
    try require(mismatch.errors.isEmpty && mismatch.transactions.count == 9
                && mismatch.warnings.contains(where: { $0.contains("Salden") }),
                "Quirin meldet Saldenabweichung")
    let legacyTrade = parsePDFText(trade, context: euro)
    try require(legacyTrade.errors.isEmpty && legacyTrade.transactions.count == 2
                && legacyTrade.warnings.contains(where: { $0.contains("Gebühren und Abrechnungsbetrag") }),
                "Quirin meldet rechnerische Gebührenabweichung")
    let existing = Security(id: "known", name: "Vorhanden", currency: "EUR", isin: "LU0690964092")
    let reuse = parsePDFText(legacy, context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "EUR"))
    try require(reuse.errors.isEmpty && reuse.securities.isEmpty && reuse.transactions.count == 2
                && reuse.transactions.allSatisfy { $0.securityId == existing.id },
                "Quirin verwendet vorhandenes Wertpapier")
    return checks + 4
}

struct QuirinBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.quirinbank"
  static func run() async throws -> Int { try runQuirinBankChecks() }
}
