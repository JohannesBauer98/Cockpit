import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runChaseChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                }
                let type: String
                let date: String
                let currency: String
                let amount: String
                let shares: String
                let note: String?
                let units: [Unit]
            }
            let file: String
            let transactions: [Row]
            let errors: [String]
        }
        let cases: [Sample]
    }
    let folder = ReferenceCase.resolve("reference/chase", isDirectory: true)
    let context = ImportContext(accountId: "chase", accountCurrency: "EUR")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
            .map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    var count = 0
    let data = try Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))
    let oracle = try JSONDecoder().decode(Oracle.self, from: data)
    for sample in oracle.cases {
        let preview = try parsePDFText(text(sample.file), context: context)
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                && preview.source == "J.P. Morgan SE (Chase)" && preview.securities.isEmpty
                && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == sample.transactions.count,
            "Chase Buchungsanzahl \(sample.file): \(preview.errors)")
        count += 1
        for (actual, expected) in zip(preview.transactions, sample.transactions) {
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            let units = zip(actual.units, expected.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency && cents($0.amount) == $1.amount
                    && $0.forexAmount == nil && $0.forexCurrency == nil && $0.exchangeRate == nil
            }
            try require(
                actual.type == expected.type && actual.date == date && actual.currency == expected.currency
                    && cents(actual.amount) == expected.amount && actual.shares == expected.shares
                    && actual.note == expected.note && actual.units.count == expected.units.count && units
                    && actual.ownerType == "account" && actual.ownerId == context.accountId
                    && actual.crossEntryId == nil && actual.securityId == nil && actual.exDate == nil,
                "Chase Originalbuchung \(sample.file) \(actual.type)")
            count += 1
        }
        let document = PortfolioDocument(
            accounts: [Account(id: context.accountId, name: "Test", currency: "EUR")],
            transactions: preview.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let actual = restored.transactions.sorted { $0.id < $1.id }
        let expected = document.transactions.sorted { $0.id < $1.id }
        try require(
            actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.id == $1.id && $0.ownerId == $1.ownerId && $0.type == $1.type
                    && $0.amount == $1.amount && $0.currency == $1.currency && $0.date == $1.date
                    && $0.note == $1.note && $0.units == $1.units
            }, "Chase XML-Rundlauf \(sample.file)")
        count += 1
    }

    let deposits = try text("Kontoauszug01.txt")
    let income = try text("Kontoauszug02.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Chase lehnt \(label) atomar ab")
        count += 1
    }
    let badBalance = income.replacingOccurrences(of: "Endsaldo: 36.472,20", with: "Endsaldo: 36.472,21")
    try reject(badBalance, "abweichenden Endsaldo")
    try reject(income.replacingOccurrences(of: "36.473,20", with: "36.473,21"), "abweichenden Kontostand der Zinszeile")
    try reject(income.replacingOccurrences(of: "Kontogutschriften: +41,16", with: "Kontogutschriften: +41,17"), "abweichende Gutschriftsumme")
    try reject(income.replacingOccurrences(of: "Kapitalertragssteuer", with: "unbekannte Steuer"), "unbekannte Steuerart")
    try reject(income.replacingOccurrences(of: "0,76 € Solidaritätszuschlag", with: "0,76 € Kapitalertragsteuer"), "doppelte Steuerart")
    try reject(income.replacingOccurrences(of: "0,76 € Solidaritätszuschlag", with: "0,76 $ Solidaritätszuschlag"), "Steuer in anderer Währung")
    try reject(deposits.replacingOccurrences(of: "Von AAenlaJXh", with: "An AAenlaJXh"), "Auszahlung mit positivem Vorzeichen")
    try reject(deposits.replacingOccurrences(of: "18. Aug. 2026 Von", with: "33. Aug. 2026 Von"), "ungültiges Buchungsdatum")
    try reject(deposits + "\n" + income, "zusammengesetzten Auszug")
    try reject(deposits.replacingOccurrences(of: "J.P. Morgan SE", with: "Andere Bank"), "fehlenden Absender")
    try reject(deposits, "abweichende Zielwährung", target: ImportContext(accountId: "chase", accountCurrency: "USD"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: deposits),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: badBalance),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 2 && Set(valid.transactionFileIds.values) == ["valid"],
        "Chase fehlerfreier Auszug bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct ChaseCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.chase"
  static func run() async throws -> Int { try runChaseChecks() }
}
