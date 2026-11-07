import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runAustrianAnadiBankChecks() throws -> Int {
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
    let folder = ReferenceCase.resolve("reference/austriananadibank", isDirectory: true)
    let context = ImportContext(accountId: "anadi", accountCurrency: "EUR")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
            .map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    var count = 0
    let samples = try ["original.pp-0.90.0.json", "synthetic.pp-0.90.0.json"].flatMap {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: folder.appendingPathComponent($0))).cases
    }
    for sample in samples {
        if sample.file == "Kontoauszug01.txt" {
            let preview = try parsePDFText(text(sample.file), context: context)
            try require(
                sample.errors.isEmpty && sample.transactions.count == 3
                    && preview.errors.contains { $0.contains("Kopf- und Tabellen-Endsaldo") }
                    && preview.transactions.isEmpty,
                "Anadi verweigert den Originalauszug mit widersprüchlichen gedruckten Salden")
            count += 1
            continue
        }
        let preview = try parsePDFText(text(sample.file), context: context)
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                && preview.source == "Austrian Anadi Bank" && preview.securities.isEmpty
                && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == sample.transactions.count,
            "Anadi Buchungsanzahl \(sample.file): \(preview.errors)")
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
                "Anadi Originalbuchung \(sample.file) \(actual.type)")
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
            }, "Anadi XML-Rundlauf \(sample.file)")
        count += 1
    }

    let cash = try text("Kontoauszug02.txt")
    let maturity = try text("Kontoauszug03.txt")
    let investment = try text("synthetic-reconciled-fixed-term-opening.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Anadi lehnt \(label) atomar ab")
        count += 1
    }
    let badBalance = cash.replacingOccurrences(
        of: "Neuer Saldo zu Ihren Gunsten 2.362,66", with: "Neuer Saldo zu Ihren Gunsten 2.362,67")
    try reject(badBalance, "abweichenden Endsaldo")
    try reject(cash.replacingOccurrences(of: "123,91", with: "123,92"), "widersprüchlichen Zinsabschluss")
    try reject(maturity.replacingOccurrences(of: "2.522,75", with: "2.522,76"), "abweichende Festgeldrückzahlung")
    try reject(maturity.replacingOccurrences(of: "7,58-", with: "7,58"), "KESt ohne Abzugszeichen")
    try reject(maturity.replacingOccurrences(of: "ABRECHNUNG ZU KONTO 00123456678", with: "ABRECHNUNG ZU KONTO UNBEKANNT"), "unbekannten Festgeldkontoverweis")
    try reject(investment.replacingOccurrences(of: "VERANLAGUNGSBETRAG             2.500,00", with: "VERANLAGUNGSBETRAG 2.501,00"), "abweichende Festgeldanlage")
    try reject(cash.replacingOccurrences(of: "09.12 Max Mustermann", with: "39.12 Max Mustermann"), "ungültiges Datum")
    try reject(cash.replacingOccurrences(of: "EUR 2.362,66", with: "USD 2.362,66"), "Fremdwährung")
    try reject(cash + "\n" + maturity, "zusammengesetzte Auszüge")
    try reject(cash.replacingOccurrences(of: "HAABAT2K", with: "ANDEREBANK"), "fehlenden Absender")
    try reject(cash, "abweichende Zielwährung", target: ImportContext(accountId: "anadi", accountCurrency: "USD"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: cash),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: badBalance),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 4 && Set(valid.transactionFileIds.values) == ["valid"],
        "Anadi fehlerfreier Auszug bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct AustrianAnadiBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.austriananadibank"
  static func run() async throws -> Int { try runAustrianAnadiBankChecks() }
}
