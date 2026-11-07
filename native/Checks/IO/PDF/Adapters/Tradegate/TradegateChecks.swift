import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runTradegateChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let amount: String
                    let currency: String
                    let forexAmount: String?
                    let forexCurrency: String?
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
            }
            struct Skip: Decodable {
                let date: String
                let amount: String
                let currency: String
                let shares: String
                let isin: String?
            }
            let file: String
            let errors: [String]
            let transactions: [Row]
            let skippedItems: [Skip]
        }
        let cases: [Sample]
    }
    let folder = ReferenceCase.resolve("reference/tradegateag", isDirectory: true)
    let oracle = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func scaled(_ value: String?, _ factor: Decimal) -> String? {
        value.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
            .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
    }
    func timestamp(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }
    var count = 0
    for sample in oracle.cases {
        let preview = try parsePDFText(text(sample.file), context: context)
        let txs = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let skips = preview.skippedItems ?? []
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty && preview.source == "Tradegate AG"
                && txs.count == sample.transactions.count && skips.count == sample.skippedItems.count,
            "Tradegate Beleg \(sample.file): \(preview.errors)")
        count += 1
        for (actual, expected) in zip(txs, sample.transactions) {
            try require(
                actual.type == expected.type && actual.date == timestamp(expected.date)
                    && scaled(actual.amount, 100) == expected.amount
                    && actual.currency == expected.currency
                    && scaled(actual.shares, 100_000_000) == expected.shares
                    && actual.note == expected.note && actual.exDate == timestamp(expected.exDate),
                "Tradegate Finanzdaten \(sample.file)")
            let units = zip(actual.units, expected.units).allSatisfy { unit, original in
                unit.type == original.type && unit.currency == original.currency
                    && scaled(unit.amount, 100) == original.amount
                    && unit.forexCurrency == original.forexCurrency
                    && scaled(unit.forexAmount, 100) == original.forexAmount
                    && scaled(unit.exchangeRate, 1) == scaled(original.exchangeRate, 1)
            }
            try require(units && actual.units.count == expected.units.count, "Tradegate Einheiten \(sample.file)")
            let security = preview.securities.first { $0.id == actual.securityId }
            try require(
                security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.currency == expected.securityCurrency && security?.name == expected.securityName,
                "Tradegate Wertpapier \(sample.file)")
            if let pair = actual.crossEntryId {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(
                    actual.ownerType == "portfolio" && actual.ownerId == "depot"
                        && cash.count == 1 && cash[0].ownerId == "cash" && cash[0].type == actual.type
                        && cash[0].date == actual.date && cash[0].amount == actual.amount
                        && cash[0].currency == actual.currency && cash[0].securityId == actual.securityId
                        && cash[0].units.isEmpty && cash[0].shares == "0",
                    "Tradegate Gegenbuchung \(sample.file)")
            } else {
                try require(actual.ownerType == "account" && actual.ownerId == "cash",
                    "Tradegate Kontobuchung \(sample.file)")
            }
            count += 4
        }
        for (actual, expected) in zip(skips, sample.skippedItems) {
            try require(
                actual.date == timestamp(expected.date) && scaled(actual.amount, 100) == expected.amount
                    && actual.currency == expected.currency && scaled(actual.shares, 100_000_000) == expected.shares
                    && actual.isin == expected.isin && !actual.reason.isEmpty && !preview.warnings.isEmpty
                    && preview.transactions.isEmpty && preview.securities.isEmpty,
                "Tradegate Nullsteuer-Hinweis \(sample.file)")
            count += 1
        }
        let document = PortfolioDocument(
            securities: preview.securities,
            accounts: [Account(id: "cash", name: "Konto", currency: "EUR")],
            portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
            transactions: preview.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let actual = restored.transactions.sorted { $0.id < $1.id }
        let expected = document.transactions.sorted { $0.id < $1.id }
        try require(
            actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.id == $1.id && $0.ownerType == $1.ownerType && $0.ownerId == $1.ownerId
                    && $0.type == $1.type && $0.amount == $1.amount && $0.currency == $1.currency
                    && $0.date == $1.date && $0.note == $1.note && $0.units == $1.units
                    && $0.securityId == $1.securityId && $0.shares == $1.shares
                    && ($0.crossEntryId == nil) == ($1.crossEntryId == nil)
            }, "Tradegate XML-Rundlauf \(sample.file)")
        count += 1
    }

    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty
                && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty,
            "Tradegate lehnt \(label) atomar ab")
        count += 1
    }
    let buy = try text("Kauf01.txt")
    let fx = try text("Dividende02.txt")
    let mixed = try text("Kauf02.txt")
    let tax = try text("Vorabpauschale02.txt")
    let adjustment = try text("Steuerausgleichsrechnung02.txt")
    let statement = try text("Kontoauszug01.txt")
    let badStatement = statement.replacingOccurrences(of: "170,23 EUR", with: "170,24 EUR")
    try reject(buy.replacingOccurrences(of: "Orderprovision 0,00", with: "Orderprovision 1,00"), "nicht belegte Handelsgebühr")
    try reject(buy.replacingOccurrences(of: "129,75 EUR wird", with: "129,76 EUR wird"), "abweichenden Verrechnungskontobetrag")
    try reject(buy.replacingOccurrences(of: "Ausführungskurs 43,2500 EUR", with: "Ausführungskurs 43,2500 USD"), "FX-Handel")
    try reject(mixed.replacingOccurrences(of: "insgesamt 1.560", with: "insgesamt 1.561"), "widersprüchliche Teilausführungen")
    try reject(mixed.replacingOccurrences(of: "Mischkurs von 19,3500", with: "Mischkurs von 19,3501"), "widersprüchlichen Mischkurs")
    try reject(fx.replacingOccurrences(of: "1,11856 EUR/USD", with: "1,11956 USD/EUR"), "falsche Kursrichtung")
    try reject(fx.replacingOccurrences(of: "Abgeführte Kapitalertragsteuer -2,74", with: "Abgeführte Kapitalertragsteuer 2,74"), "Steuer ohne Abzugsvorzeichen")
    try reject(fx.replacingOccurrences(of: "Nettobetrag 8,07", with: "Nettobetrag 8,08"), "widersprüchliches Fremdwährungsnetto")
    try reject(tax.replacingOccurrences(of: "-18,28 EUR", with: "-18,29 EUR"), "abweichende Vorabsteuer")
    try reject(adjustment.replacingOccurrences(of: "Belastung -0,44", with: "Belastung -0,43"), "abweichenden Steuerausgleich")
    try reject(badStatement, "abweichenden Endsaldo")
    try reject(statement.replacingOccurrences(of: "Saldo Rechnungsabschluss 0,00", with: "Saldo Rechnungsabschluss 1,00"), "nichtnulligen Rechnungsabschluss")
    try reject(buy + "\nStornoabrechnung\n", "Storno")
    try reject(buy + "\n" + fx, "zusammengesetzten Beleg")
    try reject(buy.replacingOccurrences(of: "Kurfürstendamm 129d", with: "Anderer Absender"), "falschen Absender")
    try reject(buy, "fehlendes Depot", target: ImportContext(accountId: "cash", accountCurrency: "EUR"))
    try reject(
        fx, "abweichende Wertpapierwährung",
        target: ImportContext(
            accountId: "cash",
            existingSecurities: [Security(id: "existing", name: "Beispiel", currency: "EUR", isin: "IE00BZ163L38")],
            accountCurrency: "EUR"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: badStatement),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 2 && Set(valid.transactionFileIds.values) == ["valid"],
        "Tradegate fehlerfreier Kauf bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct TradegateCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.tradegate"
  static func run() async throws -> Int { try runTradegateChecks() }
}
