import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runPictetChecks() throws -> Int {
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

    let folder = ReferenceCase.resolve("reference/pictetciegruppesa", isDirectory: true)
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
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count && preview.source == "Banque Pictet & Cie SA", "Aussteller \(preview.source)")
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
    try require(discrepancies.isEmpty, "Banque Pictet & Cie SA\n" + discrepancies.joined(separator: "\n"))
    let gbp = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "GBP")
    let usd = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD")
    let trade = try fixture("Kauf02.txt")
    let bond = try fixture("Kauf04.txt")
    let income = try fixture("Dividende01.txt")
    let folded = try fixture("Kauf03.txt")
    func reject(_ raw: String, _ label: String, context: ImportContext = gbp) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, "Pictet sperrt \(label)")
        checks += 1
    }
    try reject(trade.replacingOccurrences(of: "-137'088.54", with: "-137'089.54"), "abweichenden Nettobetrag")
    try reject(trade.replacingOccurrences(of: "Gross amount GBP -136'647.03\nThird", with: "Gross amount GBP -136'648.03\nThird"), "abweichenden zweiten Bruttobetrag")
    try reject(trade.replacingOccurrences(of: "Brokerage GBP -136.65", with: "Brokerage GBP 136.65"), "abweichendes Gebührenvorzeichen")
    try reject(trade.replacingOccurrences(of: "Executed quantity 4'834", with: "Executed quantity 4'835"), "abweichende Ausführungsmenge")
    try reject(bond.replacingOccurrences(of: "Executed nominal GBP", with: "Executed nominal USD"), "abweichende Nominalwährung")
    try reject(bond.replacingOccurrences(of: "Interest GBP 0.00", with: "Interest GBP 0.01"), "unbelegten Stückzins")
    try reject(income.replacingOccurrences(of: "0.9524Gross", with: "0.9525Gross"), "abweichende Dividende je Stück", context: usd)
    try reject(income.replacingOccurrences(of: "Payment date 04.08.2022", with: "Payment date 05.08.2022"), "abweichenden Zahlungstag", context: usd)
    try reject(trade + "\n" + income, "zusammengesetzte Datei")
    try reject(trade, "falsches Zielkonto", context: usd)
    try reject(trade, "fehlendes Depot", context: ImportContext(accountId: "cash", accountCurrency: "GBP"))
    let existing = Security(id: "known", name: "Vorhanden", currency: "GBP", isin: "LU0419741177")
    let reuse = parsePDFText(folded, context: ImportContext(
        accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "GBP"))
    try require(reuse.errors.isEmpty && reuse.securities.isEmpty && reuse.transactions.count == 2
                && reuse.transactions.allSatisfy { $0.securityId == existing.id && $0.amount == "196855.38" },
                "Pictet verwendet ein vorhandenes Wertpapier bei zusammengezogenem Nettobetrag")
    for (clock, date) in [("12:40:10 am", "2022-03-02T00:40:10"), ("12:40:10 pm", "2022-03-02T12:40:10")] {
        let result = parsePDFText(trade.replacingOccurrences(of: "02:40:10 pm", with: clock), context: gbp)
        try require(result.errors.isEmpty && result.transactions.count == 2
                    && result.transactions.allSatisfy { $0.date == date && $0.amount == "137088.54" },
                    "Pictet verwendet die Original-Auftragszeit \(clock)")
        checks += 1
    }
    return checks + 1
}

struct PictetCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.pictet"
  static func run() async throws -> Int { try runPictetChecks() }
}
