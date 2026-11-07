import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runSuresseDirektBankChecks() throws -> Int {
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
    let folder = ReferenceCase.resolve("reference/suressedirektbank", isDirectory: true)
    let context = ImportContext(accountId: "suresse", accountCurrency: "EUR")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ name: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
    }
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
            .map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    var count = 0
    for sample in try oracle("original.pp-0.90.0.json").cases {
        let preview = try parsePDFText(text(sample.file), context: context)
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                && preview.source == "Suresse Direkt Bank" && preview.securities.isEmpty
                && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == sample.transactions.count,
            "Suresse Buchungsanzahl \(sample.file): \(preview.errors)")
        count += 1
        for (actual, expected) in zip(preview.transactions, sample.transactions) {
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            try require(
                actual.type == expected.type && actual.date == date && actual.currency == expected.currency
                    && cents(actual.amount) == expected.amount && actual.shares == expected.shares
                    && actual.note == expected.note && actual.units.isEmpty && expected.units.isEmpty
                    && actual.ownerType == "account" && actual.ownerId == context.accountId
                    && actual.crossEntryId == nil && actual.securityId == nil && actual.exDate == nil,
                "Suresse Originalbuchung \(sample.file) \(actual.type)")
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
            }, "Suresse XML-Rundlauf \(sample.file)")
        count += 1
    }

    let interest = try text("Kontoauszug01.txt")
    let combined = try text("Kontoauszug02.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Suresse lehnt \(label) atomar ab")
        count += 1
    }
    let conflict = try oracle("synthetic-tax-conflict.pp-0.90.0.json").cases[0]
    try require(
        conflict.errors.isEmpty && conflict.transactions.count == 1
            && conflict.transactions[0].amount == "575"
            && conflict.transactions[0].units.count == 1
            && conflict.transactions[0].units[0].type == "TAX"
            && conflict.transactions[0].units[0].currency == "EUR"
            && conflict.transactions[0].units[0].amount == "125",
        "Suresse Original subtrahiert den Steuerabzug nochmals vom ausgewiesenen Netto")
    count += 1
    try reject(try text(conflict.file), "unbelegte Zinssteuer")
    let badBalance = interest.replacingOccurrences(of: "5.011,05 EUR", with: "5.011,06 EUR")
    try reject(badBalance, "abweichenden Endsaldo")
    try reject(
        interest.replacingOccurrences(of: "Auszug 1 Anlage 01", with: "Auszug 1 Anlage 02"),
        "falsche Anlagennummer")
    try reject(
        interest.replacingOccurrences(of: "Abschlusskonto : BE78", with: "Abschlusskonto : BE88"),
        "abweichendes Abschlusskonto")
    try reject(
        interest.replacingOccurrences(of: "Zu erhalten Nettozinsbetrag : 8,25", with: "Zu erhalten Nettozinsbetrag : 8,24"),
        "abweichendes Zinsnetto")
    try reject(
        combined.replacingOccurrences(of: "Voriger Saldo : 1,00", with: "Voriger Saldo : 1,01"),
        "unterbrochene Saldenkette")
    try reject(
        combined.replacingOccurrences(of: "Referenz : C2L20CW0G00A03NA", with: "Referenz nicht vorhanden"),
        "fehlende Überweisungsreferenz")
    try reject(
        combined.replacingOccurrences(of: "Ihre U¨berweisung -1,00 EUR", with: "Ihre U¨berweisung 1,00 EUR"),
        "Auszahlung mit falschem Vorzeichen")
    try reject(interest + "\n" + interest, "doppelten Auszug")
    try reject(
        interest.replacingOccurrences(of: "Kontakt : info@suressedirektbank.de", with: "Andere Bank"),
        "fehlenden Absender")
    try reject(interest, "abweichende Zielwährung", target: ImportContext(accountId: "suresse", accountCurrency: "USD"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: combined),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: badBalance),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 4 && Set(valid.transactionFileIds.values) == ["valid"],
        "Suresse fehlerfreier Auszug bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct SuresseDirektBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.suressedirektbank"
  static func run() async throws -> Int { try runSuresseDirektBankChecks() }
}
