import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runAkfBankChecks() throws -> Int {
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
    let folder = ReferenceCase.resolve("reference/akfbank", isDirectory: true)
    let context = ImportContext(accountId: "akf", accountCurrency: "EUR")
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
                && preview.source == "akf bank GmbH & Co KG" && preview.securities.isEmpty
                && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == sample.transactions.count,
            "akf bank Buchungsanzahl \(sample.file): \(preview.errors)")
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
                "akf bank Originalbuchung \(sample.file) \(actual.type)")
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
            }, "akf bank XML-Rundlauf \(sample.file)")
        count += 1
    }

    let deposits = try text("Kontoauszug01.txt")
    let fees = try text("Kontoauszug07.txt")
    let taxes = try text("Kontoauszug14.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
            "akf bank lehnt \(label) atomar ab")
        count += 1
    }
    let badBalance = deposits.replacingOccurrences(of: "34.044,32", with: "34.044,33")
    try reject(badBalance, "abweichenden Endsaldo")
    try reject(deposits.replacingOccurrences(of: "in EUR 0,00", with: "in EUR 0,01"), "abweichenden Anfangssaldo")
    try reject(deposits.replacingOccurrences(of: "08.04.2011 / 08.04.2011", with: "38.04.2011 / 08.04.2011"), "ungültige Valuta")
    try reject(deposits.replacingOccurrences(of: "Gutschrift 29.000,12", with: "Gutschrift -29.000,12"), "Gutschrift mit Minuszeichen")
    try reject(deposits.replacingOccurrences(of: "02 21.04.2011", with: "03 21.04.2011"), "widersprüchliche laufende Nummer")
    let noFeeDetails = fees.components(separatedBy: .newlines)
        .filter { !$0.hasPrefix("Gebühren für Nachbe-") && !$0.hasPrefix("stellung PIN/TAN-Liste") }
        .joined(separator: "\n")
    try reject(noFeeDetails, "Belastung ohne Folgebeschreibung")
    try reject(taxes.replacingOccurrences(of: "Abgeltungssteuer", with: "Solidaritätszuschlag"), "falsche Steuerreihenfolge")
    try reject(taxes.replacingOccurrences(of: "03 21.08.2024", with: "03 22.08.2024"), "Steuer mit anderer Valuta")
    try reject(taxes.replacingOccurrences(of: "Zinsen zu 3,550", with: "Zinssatz 3,550"), "fehlenden Zinssatz")
    try reject(deposits + "\n" + fees, "zusammengesetzten Auszug")
    try reject(deposits.replacingOccurrences(of: "akf bank GmbH & Co KG", with: "Andere Bank"), "fehlenden Absender")
    try reject(deposits, "abweichende Zielwährung", target: ImportContext(accountId: "akf", accountCurrency: "USD"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: taxes),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: badBalance),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 3 && Set(valid.transactionFileIds.values) == ["valid"],
        "akf bank fehlerfreier Auszug bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct AkfBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.akfbank"
  static func run() async throws -> Int { try runAkfBankChecks() }
}
