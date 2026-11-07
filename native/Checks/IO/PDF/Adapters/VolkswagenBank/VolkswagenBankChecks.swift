import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runVolkswagenBankChecks() throws -> Int {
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
    let folder = ReferenceCase.resolve("reference/volkswagenbank", isDirectory: true)
    let context = ImportContext(accountId: "volkswagen", accountCurrency: "EUR")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
            .map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    var count = 0
    for reference in ["original.pp-0.90.0.json", "synthetic.pp-0.90.0.json"] {
        let data = try Data(contentsOf: folder.appendingPathComponent(reference))
        let oracle = try JSONDecoder().decode(Oracle.self, from: data)
        for sample in oracle.cases {
            let preview = try parsePDFText(text(sample.file), context: context)
            try require(
                sample.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                    && preview.source == "Volkswagen Bank" && preview.securities.isEmpty
                    && (preview.skippedItems ?? []).isEmpty
                    && preview.transactions.count == sample.transactions.count,
                "Volkswagen Bank Buchungsanzahl \(sample.file): \(preview.errors)")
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
                    "Volkswagen Bank Originalbuchung \(sample.file) \(actual.type)")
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
                }, "Volkswagen Bank XML-Rundlauf \(sample.file)")
            count += 1
        }
    }

    let original = try text("Kontoauszug01.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Volkswagen Bank lehnt \(label) atomar ab")
        count += 1
    }
    let badBalance = original.replacingOccurrences(of: "10.026,55", with: "10.026,56")
    try reject(badBalance, "abweichenden Endsaldo")
    try reject(original.replacingOccurrences(of: "Abgeltungsteuer 10.01.2026 -9,01", with: "Abgeltungsteuer 11.01.2026 -9,01"), "Steuer mit abweichender Wertstellung")
    try reject(original.replacingOccurrences(of: "Solidaritätszuschlag 10.01.2026", with: "Abgeltungsteuer 10.01.2026"), "doppelte Steuerart")
    try reject(original.replacingOccurrences(of: "Gutschrift Echtzeit 05.01.2026 50,00", with: "Gutschrift Echtzeit 05.01.2026 -50,00"), "Gutschrift mit Minuszeichen")
    try reject(original.replacingOccurrences(of: "Telebanking Belastung 07.01.2026 -1,00", with: "Kontogebühr 07.01.2026 -1,00"), "unbekannte Buchungsart")
    try reject(original.replacingOccurrences(of: "Kontostand in EUR:", with: "Kontostand in USD:"), "Fremdwährung")
    try reject(original + "\n" + original, "zusammengesetzten Auszug")
    try reject(original.replacingOccurrences(of: "Volkswagen Bank  ·  38093 Braunschweig", with: "Andere Bank"), "fehlenden Absender")
    try reject(original, "abweichende Zielwährung", target: ImportContext(accountId: "volkswagen", accountCurrency: "USD"))
    let excessive = original.replacingOccurrences(of: "Abgeltungsteuer 10.01.2026 -9,01", with: "Abgeltungsteuer 10.01.2026 -39,01")
        .replacingOccurrences(of: "10.026,55", with: "9.996,55")
    try reject(excessive, "Steuer über dem Zinsbrutto")

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: original),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: badBalance),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 5 && Set(valid.transactionFileIds.values) == ["valid"],
        "Volkswagen Bank fehlerfreier Auszug bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct VolkswagenBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.volkswagenbank"
  static func run() async throws -> Int { try runVolkswagenBankChecks() }
}
